# KVM agent

[中文说明](README.zh.md)

**Real hands for your AI agent.**

A small box that plugs into your computer and lets your agent work with software at the physical level: it looks at the screen and uses a real keyboard and mouse.

**If a person can use a program by looking at the screen and using a keyboard and mouse, so can it.** The program needs no API and nothing in it has to change.

Tell your agent what you want done; the box does it and hands the result back. While you are using the computer, jobs wait in a list; when you walk away, it carries on with them.

**It has an open MCP interface, so any agent can use it**: Claude Code, Codex, Cursor, Gemini CLI, or one you wrote yourself. [How to connect](#connect-your-agent)

**It is an open-source hardware design.** A small Linux board watches the screen over HDMI and acts as a keyboard and mouse over USB. The computer gets a small app, KVMBox, which the board brings along. Choose the board and the parts yourself: [the idea and what it takes](#the-hardware).

## Software, at the physical level

- **It sees.** The computer's picture goes into the box over HDMI, and the box reads the text and finds the icons itself. When a program offers no API and does not tell where its buttons are, it works by sight alone.
- **It acts through hardware.** Keys and clicks go into the computer over USB. The computer sees a USB keyboard and mouse, not simulated input.
- **It moves like a hand.** The mouse glides along a slight curve, slow at the start and the end; buttons and keys go down and come up again; the wheel turns notch by notch. Chinese text goes to the clipboard and is pasted with ⌘V.
- **Any kind of program.** A chat app, a web page, a program that came with the system: the same eyes and the same hands. Being able to use a program does not mean that every job succeeds: it looks again afterwards, and stops or tries again when something is off.

## See it work

https://github.com/user-attachments/assets/c92ba1ec-b598-42ac-880e-ff5600493cc8

This is the whole film, 2 min 15 s; you can also [download it](media/kvm-agent.mp4). The mouse and the keys drawn at the bottom left are what it is pressing at that moment. Waiting and wrong turns are cut; chats, people's names, friends' posts, search history and the names of the apps are blurred.

These are takes that worked; it does not work every time. Full permission was switched on for filming; by default it asks before it presses a send button.

**The task list.** Hand over three jobs at once and walk away. Once nobody touches the keyboard or mouse, it counts down from ten and does them one by one: the calculator, tidying a file away, finding a post on the web and reading it. Come back, open the list, and every job has its result and a screenshot. The wait was set to 1 minute for filming; the default is 3. The web search needed a second try; the first is cut.

![The task list](media/list.gif)

**Send a file.** It finds the chat in a chat app, pastes the file and sends it. This app does not tell other programs where its buttons are, so it works by sight alone. Nothing was cut here.

![Send a file](media/send-file.gif)

**Like and comment.** It searches on a web page, opens a post, reads on, likes it and comments one maple leaf.

![Like and comment](media/like-comment.gif)

**Scroll and like.** It turns the wheel notch by notch through friends' posts until it finds the right one, opens the two dots and clicks Like.

![Scroll and like](media/scroll-like.gif)

## What it does

- **A task list: it waits its turn.** While you are using the computer, jobs from other agents go on a list; click the arrow icon on the desktop to see it. Once you have not touched the keyboard or mouse for 3 minutes, nobody is speaking and no film or meeting is on, it does them one by one. Touch either and it stops; the rest waits for the next time. Change the time or switch it off under `离开时执行` in the settings.
- **Hand over the whole job.** Your agent says what it wants with `task`: the box looks, acts and checks by itself, then returns the result and a screenshot. Your agent does not have to steer every click.
- **Cheap to run.** In one hour of logged use, DeepSeek flash did 49 jobs for 0.43 yuan (about 6 US cents) in model fees; larger models cost a lot more.

You can also use it directly, without another agent:

- **Type or talk.** Press ⌃⇧Space and say what you want, or hold it while you speak. Any other keys will do, a single ⌘ or ⌥ too, and it can bring up a line to type in instead (in the settings). Say something else at any time to change course; press Esc twice or move the mouse to stop it.
- **Any model.** Claude, OpenAI, Gemini, DeepSeek, Qwen, Kimi, GLM, Doubao, OpenRouter, or Ollama and LM Studio on your own computer: pick one and enter its key. For anything else enter the address and the model's name. Anthropic Messages, OpenAI Chat Completions and OpenAI Responses are all understood, and the app finds out which one it is. The model has to support tools; it does not have to see pictures. A button tries it out and tells you whether it works. Keys are kept in the Mac's keychain, with an encrypted copy in the box. Tried with a real key so far: DeepSeek, in two of the formats, and Qwen. The others follow their makers' documentation and were tested against simulated servers.
- **It can point.** Ask "where do I change this?" and it circles the place on your screen.
- **Learns.** After a job it looks back in the background and writes the steps that worked down as a skill, so the next job of that kind takes one go. When a skill stops working it is changed; when the change does not hold, the old version comes back. Say "from now on always…" and it remembers that too. Read, change or delete all of it in the settings, or switch it off there; underneath it is plain files in `~/Library/Application Support/KVMBox/learned`.
- **Installs itself.** The box carries a small USB disk. On a new computer the installer window opens by itself.

## Connect your agent

Any agent that speaks MCP can use it, in one of two ways:

**On the computer the box is plugged into.** When KVMBox is installed it writes the settings for Claude Code, Claude for desktop, Codex, Cursor, Gemini CLI and Windsurf, whichever are there. For any other agent, add this to its MCP settings (the path on a Mac, with your own user name):

```json
{
  "mcpServers": {
    "kvm": {
      "command": "/Users/YOUR-NAME/Applications/KVMBox.app/Contents/MacOS/KVMBox",
      "args": ["mcp"]
    }
  }
}
```

**On another computer in your network.** The address is `https://ADDRESS-OF-THE-BOX:8443/mcp`, with the header `Authorization: Bearer KEY`. The box makes the key itself and keeps it in `/etc/kvmd/user/kvm/key`. It also signs its own certificate, so your agent has to be told to trust it; the host name in the certificate is set in `box/src/kvm.py`, change it to the name of your box.

Your agent then has three tools:

| Tool | What it does |
|---|---|
| `task` | Takes a whole job, does it, returns the result and a screenshot. While you are using the computer, it goes on the list |
| `look` | Looks at the screen: the buttons, fields and text in the front window, with a screenshot if wanted |
| `do` | Every step under your agent's control: a series of clicks, keys, scrolling and pasting in one call |

Claude Code and Codex have done real work with it so far. The rest follows the MCP standard; both ways were tried with a client it did not know, which got the three tools listed.

## The hardware

The idea is to keep the agent's eyes and hands outside the computer:

1. **See.** To the computer the box is a monitor; the picture comes in over HDMI.
2. **Read.** The box reads text and finds icons by itself and turns the picture into a list of names and places. Where a program is willing to tell KVMBox on the computer the names of its buttons, those are used too, which is a little quicker; where it is not, sight alone has to do.
3. **Think.** The model does not guess coordinates from a picture. It names what to click and gives a whole list of steps at once. Only icons without a name are looked up in the picture, and the box remembers them.
4. **Act.** The box presses keys and moves the mouse over USB. The computer sees an ordinary USB keyboard and mouse.
5. **Check.** It looks at the screen again afterwards, and stops or tries again when something is off.

To build your own, the board needs:

| What | What for | Where in the code |
|---|---|---|
| HDMI input, 1920×1080 | seeing the screen | `box/src/eye.py`, `box/src/pic.c`, `box/src/S50kvm` |
| A USB port that can act as a device (Linux USB gadget) | keyboard, mouse, small disk, and the serial line to KVMBox | `box/src/usb.sh`, `box/src/hands.py` |
| Enough power for the text models, better with an AI chip | reading text locally, with PP-OCRv6 | `box/src/eye_ax.c`, the two models in `box/build/` |
| Linux, Python 3.12 with aiohttp and Pillow | the main program | the other files in `box/src/` |
| A network | reaching the model; without one of its own, the box goes out through the computer over USB | `box/src/net.py` |

Ours has a dual-core 32-bit ARM processor and 512 MB of memory, which is enough. **The code here has only ever run on that one board.** Capturing the picture, reading text and the installation are written for its chip and its system, so another board means changing those parts yourself.

## Status

An early version. So far it has been installed and used with one board and one Mac Mini only.

| | |
|---|---|
| Mac app (macOS 13+, voice needs 26+) | works; not yet tried on a second Mac |
| Conversation, voice, drawing on the screen, the list | Mac only |
| The window that asks before sending or paying | written, not yet tried on a real machine |
| Stopping when you touch the keyboard or mouse during jobs from the list | written, not yet tried on a real machine; with direct commands it was tried and does stop |
| Another board | not tried |
| Unlocking a locked screen by itself | written, Mac only, not yet tried on a real lock screen |
| Windows and Linux helpers | written and compiled, never run on a real machine |

The interface is in Chinese for now.

## Install

1. Connect the board's HDMI and USB, put Linux on it, enable SSH and give it your public key: `ssh-copy-id root@ADDRESS-OF-THE-BOARD`. Put that address into the environment variable `KVM_BOX`.
2. Change the files in the table above that depend on the board, then rebuild the part that reads text and takes the pictures: `pip install ziglang`, then `box/src/build.sh`. With the same board as ours there is nothing to change or rebuild; its model is named at the top of `box/install.sh`. Building needs six header files from the chip's maker, whose licence does not allow us to pass them on; their names and source are in [THIRD-PARTY.md](THIRD-PARTY.md).
3. Run `app/mac/build.sh` (needs Xcode 26 or later), `box/disk.sh` and `box/install.sh off`, in this order. For the Windows helper, run `ZIG=/path/to/zig app/windows/build.sh` before `box/disk.sh`.

**With another board, read `box/install.sh` before you run it.** It is written for the factory system of ours: it turns off the maker's web back end and cloud service (`box/install.sh maker` brings them back) and changes how memory is split in the boot arguments. Make a backup first.

## Safety

- The settings have two levels of permission (Mac only). They cover what you ask for, jobs from other agents, and agents that use `do` themselves:
  - Ask first (`关键操作需确认`, the default): buttons that send, publish, delete or pay are pressed only after you agree in a window. This goes by the button's name, so it is not foolproof, and it has not been tried on a real machine yet: start with something that does not matter.
  - Full permission (`完全权限`): those are pressed at once as well, without asking.
- Known problem: with full permission on, it may press "Allow" by itself when the system asks for access, for example to the files on your desktop. It happened once during filming. Until this is fixed, do not leave it alone with full permission.
- A message on the list goes out only after you have pressed `确认发送` for exactly that text and that person; change one letter and you have to press it again. With full permission this is not asked.
- While doing a job it does not type passwords, codes or payment details. The one exception is the lock screen: if you save your login password under `离开时执行` in the settings, it unlocks the Mac while you are away, does what is on the list and locks it again. Save none and it never does this. The password is kept only in the Mac's keychain and goes to the box over the USB cable at the moment it is typed; other agents have no tool to unlock the screen.
- MCP on your local network works only with the key that the box made for itself. Whoever has the key can operate this computer, so keep it safe.
- What you say and the text in the front window go to the model you chose; sometimes a screenshot too. With a model on your own computer, none of this leaves it.
- If the box holds a key for Alibaba Cloud Model Studio (Bailian), speech is sent to Alibaba Cloud by default, whichever model you chose. To keep your voice on the Mac, choose `本机` under `听写` in the settings. Without that key, or offline, speech is recognised on the Mac.
- Skills and habits are kept in the box and on your Mac, the names of buttons it has pressed in the box. They go to the model you chose when they are needed. Anything that looks like a password, a key or an ID number is not kept. Jobs from other agents can become skills but never change your habits.
- Some programs and platforms forbid automation and penalize an AI that likes or comments in place of a person. The likes and the comment in the film were each made once, as a demonstration, from our own accounts. Do not use it to farm likes or send bulk messages. Read the terms of a program first; you are responsible for what you do with this.

## Licence

MIT for the code. The text models are not ours: PaddleOCR's PP-OCRv6 (Apache 2.0), in the version converted by AXERA-TECH (MIT). Sources and licences: [THIRD-PARTY.md](THIRD-PARTY.md). This project is not connected with any company named here.
