# KVM agent: the open-source hardware alternative to Skydive

[中文说明](README.zh.md)

**Real hands for your AI agent.**

A small box that plugs into your computer and lets your agent work with software at the physical level: it looks at the screen and uses a real keyboard and mouse.

**If a person can use a program by looking at the screen and using a keyboard and mouse, so can it.** The program needs no API and nothing in it has to change.

Say what you want, or let your agent hand it over; the box does it and gives the result back. While you are using the computer, jobs wait in a list; when you walk away, it carries on with them, even with the screen locked.

**Just talk to it.** Say "Open the text editor and write a line", and it writes. Say "No, make it four, not three", and it changes that. [See it listen](#see-it-work)

**Unlike Skydive, it keeps its hands outside the computer.** That is why it can work at the locked screen, and why the agent and the model are your choice. [What is different](#how-it-differs-from-skydive)

**It has an open MCP interface, so any agent can use it**: Claude Code, Codex, Cursor, Gemini CLI, or one you wrote yourself. It does the thinking, the box does the work. [How to connect](#connect-your-agent)

**It is an open-source hardware design.** A small Linux board joins the computer with one full-featured USB-C cable: the picture comes in over it, and the keys and the mouse go out over it. The computer gets a small app, KVMBox, which the board brings along. You can build the board yourself, no finished device needed: [parts and how](#build-the-board-yourself).

## Software, at the physical level

- **It sees.** The computer's picture goes into the box over USB-C, and the box reads the text and finds the icons itself. When a program offers no API and does not tell where its buttons are, it works by sight alone.
- **It acts through hardware.** Keys and clicks go into the computer over the same cable. The computer sees a USB keyboard and mouse, not simulated input.
- **It moves like a hand.** The mouse glides along a slight curve, slow at the start and the end; buttons and keys go down and come up again; the wheel turns notch by notch. Chinese text goes to the clipboard and is pasted with ⌘V.
- **Any kind of program.** A chat app, a web page, a program that came with the system: the same eyes and the same hands. Being able to use a program does not mean that every job succeeds: it looks again afterwards, and stops or tries again when something is off.

## See it work

**What it does for you, in two minutes.**

https://github.com/user-attachments/assets/1955c7c7-9774-4b33-b342-84b8304b0341

This one is animated, with Chinese titles, and time is shortened. Moving the box to another computer and carrying on there, as the film says, has not been tried on a second computer yet.

**And the real recordings.**

https://github.com/user-attachments/assets/9e9ce57f-2c4b-4028-ac1f-289a032d51e2

All of it, 4 min 7 s; you can also [download it](media/kvm-agent.mp4). Only the part with the voice has sound. The mouse and the keys drawn at the bottom left are what it is pressing at that moment. Waiting and wrong turns are cut; chats, people's names, friends' posts, search history, the names of the apps and the password field on the lock screen are blurred.

These are takes that worked; it does not work every time. Full permission was switched on for filming; by default it asks before it presses a send button.

**Claude plans, the box does it.** First settle the plan in Claude: when a shoot day starts, when it wraps, how long it takes. Say "Go ahead", and Claude hands the jobs to the box one at a time: check the total on the calculator; once the result is back and matches the plan, write the timetable in the text editor, with a big bold title. Before filming, Claude was told to keep it short, to hand over one job at a time and which font sizes to use; that is not shown. Some waiting is cut. Any other agent works through [the same interface](#connect-your-agent).

![Claude plans, the box does it](media/claude-plans.gif)

**Just say it.** Say "Open the text editor and write: Friday, 3 pm, off to see the autumn leaves", and it writes the line. Say "No, make it four, not three", and it changes that. Say "Too small. Bigger, and bold", and it does that too. The voice in the film is synthetic: it came out of the speakers and back in through the microphone. The recognition and the work are real. The pauses between the sentences are cut.

![Just say it](media/voice.gif)

**It works at the locked screen.** Nobody is there, the screen is locked and the display asleep. When it is time, the box wakes the screen, types the password you stored beforehand, does the job on the list and locks the screen again. A few seconds of waiting for the model are cut.

![It works at the locked screen](media/locked.gif)

**The box on its own.** Our program on the computer has quit; only the box is left. Where the pieces stand is read from the picture, and a move is a real press, drag and release. The three opening moves were planned by Claude Code in one go after it had looked at the board; the replies were not taken into account. Nothing was cut here.

![The box on its own](media/box-alone.gif)

**The task list.** Hand over three jobs at once and walk away. Once nobody touches the keyboard or mouse, it counts down from ten and does them one by one: the calculator, tidying a file away, finding a post on the web and reading it. Come back, open the list, and every job has its result and a screenshot. The wait was set to 1 minute for filming; the default is 3. The web search needed a second try; the first is cut.

![The task list](media/list.gif)

**Send a file.** It finds the chat in a chat app, pastes the file and sends it. This app does not tell other programs where its buttons are, so it works by sight alone. Nothing was cut here.

![Send a file](media/send-file.gif)

**Like and comment.** It searches on a web page, opens a post, reads on, likes it and comments one maple leaf.

![Like and comment](media/like-comment.gif)

**Scroll and like.** It turns the wheel notch by notch through friends' posts until it finds the right one, opens the two dots and clicks Like.

![Scroll and like](media/scroll-like.gif)

## How it differs from Skydive

With both, you say what you want and an AI works the computer. [Skydive](https://openai.com/index/meet-skydive) is software inside the computer; KVM agent keeps its eyes and hands outside.

| | KVM agent | Skydive |
|---|---|---|
| Locked screen | unlocks it, does the job, locks it again (tried on a Mac) | [does not work](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/) |
| Who is in charge | any agent that speaks MCP, with the model you choose | used in the ChatGPT desktop app; [no plans for other models](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/) in the short term |
| How it sees and acts | one USB-C cable for the picture, the keyboard and the mouse; with our app on the computer closed it can still look and click | needs [screen recording and accessibility permissions](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/) |
| System | anything with a full-featured USB-C port, or HDMI and USB as two cables; so far only really used with a Mac | [macOS 26 or later](https://help.openai.com/articles/20001745), no Windows version yet |
| What it takes | a board you put together yourself, and model fees by use; the code is MIT | a ChatGPT Pro or Business Premium plan |

**Skydive is faster and needs no extra hardware.** If you only use it on your own Mac while you sit in front of it, it is the easier choice. KVM agent is for work that goes on while you are away and the screen is locked, or with your own agent and model.

The Skydive column was checked on 18 December 2026 and may change.

## What it does

- **It works at the locked screen.** Save your login password under `离开时执行` in the settings, and once you are away it unlocks the Mac, does what is on the list and locks it again. Save none and it never unlocks. Mac only.
- **A task list: it waits its turn.** While you are using the computer, jobs from other agents go on a list; click the arrow icon on the desktop to see it. Once you have not touched the keyboard or mouse for 3 minutes, nobody is speaking and no film or meeting is on, it does them one by one. Touch either and it stops; the rest waits for the next time. Change the time or switch it off under `离开时执行` in the settings.
- **You have priority on Mac.** The pointer is blue-grey when idle and orange while KVMBox has control. Direct commands wait for 8 seconds of inactivity. Move the mouse, click, scroll or type to interrupt. KVMBox then needs a full minute without input before it can take control again. Update both the box and the Mac helper to use this feature.
- **Recover a missed step.** When a control cannot be found, KVMBox can ask a vision model to choose a different approach from a redacted view of the window. It checks the target again before acting. If a send is unconfirmed, it stops to avoid a duplicate.
- **Open a WeChat group on Mac.** Use `chat 群:示例群` as a `do` step to open a group without sending anything. KVMBox checks the current chat and recent chats, then searches by full name and keywords. It checks the group title and member count before sending and stops if it cannot distinguish groups with the same name.
- **Verify a private chat on Mac.** KVMBox skips search by internal WeChat ID. To use a local contact index for fallback verification, set `KVM_PEER_CLI` to the absolute path of a trusted executable in the Mac helper’s environment. It must accept `tool call <operation> --json <arguments>` and return one JSON object per record for `wechat/search_contacts` and `wechat/get_session_history` (see [Peer.swift](app/mac/Peer.swift)). Without a provider, the helper stops when this check is required.
- **Hand over the whole job.** Your agent says what it wants with `task`: the box looks, acts and checks by itself, then returns the result and a screenshot. Your agent does not have to steer every click.
- **Cheap to run.** In one hour of logged use, DeepSeek flash did 49 jobs for 0.43 yuan (about 6 US cents) in model fees; larger models cost a lot more.

You can also use it directly, without another agent:

- **Type or talk.** Press ⌃⇧Space and say what you want, or hold it while you speak. Any other keys will do, a single ⌘ or ⌥ too, and it can bring up a line to type in instead (in the settings). Say something else at any time to change course; press Esc twice or move the mouse to stop it.
- **Any model.** Claude, OpenAI, Gemini, DeepSeek, Qwen, Kimi, GLM, Doubao, OpenRouter, or Ollama and LM Studio on your own computer: pick one and enter its key. For anything else enter the address and the model's name. Anthropic Messages, OpenAI Chat Completions and OpenAI Responses are all understood, and the app finds out which one it is. The model has to support tools; it does not have to see pictures. A button tries it out and tells you whether it works. Keys are kept in the Mac's keychain, with an encrypted copy in the box. Tried with a real key so far: DeepSeek, in two of the formats, and Qwen. The others follow their makers' documentation and were tested against simulated servers.
- **It can point.** Ask "where do I change this?" and it circles the place on your screen.
- **Learns.** After a job it looks back in the background and writes the steps that worked down as a skill, so the next job of that kind takes one go. When a skill stops working it is changed; when the change does not hold, the old version comes back. Say "from now on always…" and it remembers that too. Read, change or delete all of it in the settings, or switch it off there; underneath it is plain files in `~/Library/Application Support/KVMBox/learned`.
- **Nothing to download.** The box carries a small USB disk. On a new computer, open the disk "KVM", double-click KVMBox and agree once.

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
| `task` | Takes a whole job, does it, returns the result and a screenshot. While you are using the computer, it goes on the list. `title` names the job, shown at the top of the screen while it runs |
| `look` | Looks at the screen: the buttons, fields and text in the front window, with a screenshot if wanted |
| `do` | Every step under your agent's control: a series of clicks, long presses, keys, scrolling and pasting in one call, also with Ctrl, ⌘ and the like held down while it clicks, drags or scrolls. `about` says what it is for, shown at the top of the screen |

Claude Code and Codex have done real work with it so far. The rest follows the MCP standard; both ways were tried with a client it did not know, which got the three tools listed.

## The hardware

The idea is to keep the agent's eyes and hands outside the computer:

1. **See.** To the computer the box is a monitor; the picture comes in over USB-C.
2. **Read.** The box reads text and finds icons by itself and turns the picture into a list of names and places. Where a program is willing to tell KVMBox on the computer the names of its buttons, those are used too, which is a little quicker; where it is not, sight alone has to do.
3. **Think.** The model does not guess coordinates from a picture. It names what to click and gives a whole list of steps at once. Only icons without a name are looked up in the picture, and the box remembers them.
4. **Act.** The box presses keys and moves the mouse over the same cable. The computer sees an ordinary USB keyboard and mouse.
5. **Check.** It looks at the screen again afterwards, and stops or tries again when something is off.

### Build the board yourself

You do not need a finished device; you can put the parts together yourself. There are two ways:

**1. From ready-made parts, no circuit board to design.** These parts follow [PiKVM's DIY guide](https://docs.pikvm.org/v2/), which also shows the wiring and the power supply:

| Part | What for |
|---|---|
| Raspberry Pi 4 (2 GB is enough) | the main board, runs Linux; its USB-C port can act as a USB keyboard and mouse |
| HDMI-to-CSI bridge with the TC358743 chip | takes in the computer's picture, up to 1920×1080 at 50 Hz |
| USB-C power splitter | power on one side, keyboard and mouse to the computer on the other |
| microSD card of 16 GB or more, 5 V 3 A supply, HDMI and USB cables | system, power, connections; a computer with only USB-C also needs a USB-C to HDMI adapter |

Built this way it takes two cables: HDMI for the picture, USB for the keyboard and mouse. Do not take a Raspberry Pi 5: PiKVM says it cannot use this kind of bridge.

**2. Design your own board, with a single USB-C cable.** These are the two main chips on the board we got working, as a starting point:

| Chip | What for |
|---|---|
| Axera AX620QP (AX620E series) | dual-core 32-bit ARM with an AI unit, with 512 MB of memory; the text models in this repository are converted for this series |
| GSV1127 | hands the picture that comes in over USB-C to the main chip |

**To be clear:** the code here has so far run on one AX620QP board only, and that board was ready-made, not our own design. As far as we know, nobody has finished either way yet, and we have no schematics to offer. For the Raspberry Pi, these parts have to change:

- `box/src/eye.py`, `box/src/pic.c`, `box/src/S50kvm`: take the picture from the TC358743.
- `box/src/eye_ax.c`: read text on the Pi instead; [the models as ONNX are here](https://huggingface.co/AXERA-TECH/PPOCR_v6/tree/main/onnx). The speed has not been measured.
- `box/install.sh`: installation steps that suit the Pi's system.
- `box/src/usb.sh`: uses Linux's standard USB gadget functions, so it should need little change.

If you get it working, or get stuck, please open an issue.

### What any other board needs

| What | What for | Where in the code |
|---|---|---|
| A port that takes in the picture at 1920×1080: full-featured USB-C is simplest, an HDMI input will do | seeing the screen | `box/src/eye.py`, `box/src/pic.c`, `box/src/S50kvm` |
| A USB port that can act as a device (Linux USB gadget) | keyboard, mouse, small disk, and the serial line to KVMBox | `box/src/usb.sh`, `box/src/hands.py` |
| Enough power for the text models, better with an AI chip | reading text locally, with PP-OCRv6 | `box/src/eye_ax.c`, the two models in `box/build/` |
| Linux, Python 3.12 with aiohttp and Pillow | the main program | the other files in `box/src/` |
| A network | reaching the model; without one of its own, the box goes out through the computer over USB | `box/src/net.py` |

A dual-core 32-bit ARM processor and 512 MB of memory are enough. Capturing the picture, reading text and the installation are written for the AX620QP board, so another board means changing those parts yourself.

## Status

An early version. So far it has been installed and used with one board and one Mac Mini only.

| | |
|---|---|
| Mac app (macOS 13+, voice needs 26+) | works; not yet tried on a second Mac |
| Conversation, voice, drawing on the screen, the list | Mac only |
| The window that asks before sending or paying | written, not yet tried on a real machine |
| Stopping when you touch the keyboard or mouse during jobs from the list | written, not yet tried on a real machine; with direct commands it was tried and does stop |
| A board you put together or designed yourself | not tried yet; [parts and what to change](#build-the-board-yourself) |
| Unlocking a locked screen by itself | works, Mac only; tried twice on a real lock screen, and both jobs were done |
| The box alone, with the app on the computer closed | looking, clicking and dragging work; voice, the task list and unlocking need the app |
| Windows and Linux helpers | written and compiled, never run on a real machine |

The interface is in Chinese for now.

## Install

1. Join the board to the computer with a full-featured USB-C cable (without such a port, use HDMI and USB), put Linux on it, enable SSH and give it your public key: `ssh-copy-id root@ADDRESS-OF-THE-BOARD`. Put that address into the environment variable `KVM_BOX`.
2. Change the files in the table above that depend on the board, then rebuild the part that reads text and takes the pictures: `pip install ziglang`, then `box/src/build.sh`. With the same board as ours there is nothing to change or rebuild; its model is named at the top of `box/install.sh`. Building needs six header files from the chip's maker, whose licence does not allow us to pass them on; their names and source are in [THIRD-PARTY.md](THIRD-PARTY.md).
3. Run `app/mac/build.sh` (needs Xcode 26 or later), `box/disk.sh` and `box/install.sh off`, in this order. For the Windows helper, run `ZIG=/path/to/zig app/windows/build.sh` before `box/disk.sh`.

**With another board, read `box/install.sh` before you run it.** It is written for the factory system of ours: it turns off the maker's web back end and cloud service (`box/install.sh maker` brings them back) and changes how memory is split in the boot arguments. Make a backup first.

## Safety

- The settings have two levels of permission (Mac only). They cover what you ask for, jobs from other agents, and agents that use `do` themselves:
  - Ask first (`关键操作需确认`, the default): buttons that send, publish, delete or pay are pressed only after you agree in a window. This goes by the button's name, so it is not foolproof, and it has not been tried on a real machine yet: start with something that does not matter.
  - Full permission (`完全权限`): those are pressed at once as well, without asking.
- Known problem: with full permission on, it may press "Allow" by itself when the system asks for access, for example to the files on your desktop. It happened once during filming. Until this is fixed, do not leave it alone with full permission.
- A message on the list goes out only after you have pressed `确认发送` for exactly that text and that person; change one letter and you have to press it again. With full permission this is not asked.
- At either permission level, KVM can handle verification on the current page when the site allows it, including images, puzzles, sliders and selections. It only uses an SMS or email code you supply for that step, on the page that requested it. Checks that require you personally are left to you. Connected agents still follow their own rules.
- KVM hides verification codes in step logs when it can identify the field by name. Screenshots and requests to the model can still include codes. Keep them out of queued jobs.
- Enter passwords, payment details and payment verification codes yourself. The lock screen is the one exception for passwords. If you save your login password under `离开时执行` in the settings, it unlocks the Mac while you are away, does what is on the list and locks it again. Save none and it never does this. The password is kept only in the Mac's keychain and goes to the box over the USB cable at the moment it is typed. Other agents have no tool to unlock the screen directly, but jobs they put on the list are also done that way once you are away; if you do not want this, do not save the password.
- MCP on your local network works only with the key that the box made for itself. Whoever has the key can operate this computer, so keep it safe.
- What you say and the text in the front window go to the model you chose; sometimes a screenshot too. With a model on your own computer, none of this leaves it.
- If the box holds a key for Alibaba Cloud Model Studio (Bailian), speech is sent to Alibaba Cloud by default, whichever model you chose. To keep your voice on the Mac, choose `本机` under `听写` in the settings. Without that key, or offline, speech is recognised on the Mac.
- Skills and habits are kept in the box and on your Mac, the names of buttons it has pressed in the box. They go to the model you chose when they are needed. KVM filters out text that looks like a password, verification code, key or ID number. Jobs from other agents can become skills but never change your habits.
- Some programs and platforms forbid automation and penalize an AI that likes or comments in place of a person. The likes and the comment in the film were each made once, as a demonstration, from our own accounts. Do not use it to farm likes or send bulk messages. Read the terms of a program first; you are responsible for what you do with this.

## Licence

MIT for the code. The text models are not ours: PaddleOCR's PP-OCRv6 (Apache 2.0), in the version converted by AXERA-TECH (MIT). Sources and licences: [THIRD-PARTY.md](THIRD-PARTY.md). This project is not connected with any company named here.
