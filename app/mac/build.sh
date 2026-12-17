#!/bin/zsh
# Builds KVMBox.app for both kinds of Mac and signs it with a key of our own (no developer account). The same key every time: otherwise macOS forgets
# the Accessibility switch after each new version. The key stays on this Mac, in ~/.config/kvm/sign; whoever has it could pass as this program.
set -e; cd "${0:A:h}"; K="$HOME/.config/kvm/sign"; mkdir -p build
if [ ! -f "$K/kvm.keychain-db" ]; then
  mkdir -p "$K"; chmod 700 "$K"; (umask 077; openssl rand -hex 24 > "$K/pass")
  openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -keyout "$K/key.pem" -out "$K/cert.pem" -subj "/CN=KVM Box" -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null; chmod 600 "$K/key.pem"
  security create-keychain -p "$(cat "$K/pass")" "$K/kvm.keychain-db"; security set-keychain-settings "$K/kvm.keychain-db"; security unlock-keychain -p "$(cat "$K/pass")" "$K/kvm.keychain-db"
  security import "$K/key.pem" -k "$K/kvm.keychain-db" -T /usr/bin/codesign >/dev/null; security import "$K/cert.pem" -k "$K/kvm.keychain-db" >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(cat "$K/pass")" "$K/kvm.keychain-db" >/dev/null 2>&1
fi
python3 check.py *.swift
for a in arm64 x86_64; do xcrun swiftc -O -swift-version 5 -target $a-apple-macos13.0 -o build/kvm-$a *.swift 2>&1 | grep -E "error" && exit 1 || true; done
A=build/KVMBox.app; rm -rf $A; mkdir -p $A/Contents/MacOS $A/Contents/Resources; cp Info.plist $A/Contents/; cp ../icon.icns $A/Contents/Resources/; lipo -create build/kvm-arm64 build/kvm-x86_64 -output $A/Contents/MacOS/KVMBox; strip -x $A/Contents/MacOS/KVMBox 2>/dev/null || true; xattr -cr $A; find $A -name "._*" -delete
security unlock-keychain -p "$(cat "$K/pass")" "$K/kvm.keychain-db"; codesign --force --keychain "$K/kvm.keychain-db" -s "$(openssl x509 -in "$K/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//;s/://g')" $A
codesign --verify --strict $A; codesign -d -r- $A 2>&1 | tail -1; du -sh $A
