# Hermit

[![Download for Mac](https://img.shields.io/badge/download-Mac-4E1F96?logo=apple&logoColor=white)](https://hermit.my/dmg)
[![iPhone on TestFlight](https://img.shields.io/badge/TestFlight-iPhone-4E1F96?logo=apple&logoColor=white)](https://testflight.apple.com/join/ed9vUh7d)
[![Hermit 1.3 on Hugging Face](https://img.shields.io/badge/model-Hermit%201.3-FFD21E?logo=huggingface&logoColor=black&labelColor=111111)](https://huggingface.co/aiquantgod/Hermit-1.3-4B-MLX-5bit)
[![License: MIT](https://img.shields.io/badge/license-MIT-4E1F96.svg)](LICENSE)

Hermit is a wallet for iPhone and Mac with an AI assistant that runs on the device. You ask it in plain words to swap,
bridge, trade or pay. It prepares the move, and nothing leaves your wallet until you approve it with Face ID or Touch
ID. We didn't want our balances and plans on somebody's server, so the model lives on your device, and your chats
stay there.

<p align="center">
<img src="docs/img/screens/offline.jpg" width="30%" alt="Hermit's home screen on iPhone: your own AI, works offline.">
<img src="docs/img/screens/approve.jpg" width="30%" alt="The approval sheet: every check listed, and nothing moves until you approve with Face ID.">
</p>

## Try it

Hermit is a native app for Apple silicon Macs and iPhones, so it won't run on Linux or Windows.

| You&nbsp;have | Do this | You'll see |
| --- | --- | --- |
| A&nbsp;Mac (Apple&nbsp;silicon, macOS&nbsp;26) | Download https://hermit.my/dmg, drag Hermit to Applications, open it | The app, notarized by Apple. No Xcode, no account, no invite code |
| An&nbsp;iPhone (iOS&nbsp;26) | Join the iPhone beta on TestFlight: https://testflight.apple.com/join/ed9vUh7d | Hermit on your iPhone, installed through Apple's TestFlight |
| A&nbsp;Mac, through&nbsp;TestFlight | Join the Mac beta on TestFlight: https://testflight.apple.com/join/P66H5DF8 | The same Mac app as the download, updated through TestFlight |
| A&nbsp;Mac with&nbsp;Xcode 26 | Build and run it yourself: `brew install xcodegen && xcodegen generate`, open `Hermit.xcodeproj`, pick the Hermit scheme and press Run ([docs/BUILD.md](docs/BUILD.md)) | The app, built from this repository on your own Mac. `bash scripts/core-tests.sh` runs its tests too |

On first launch the model downloads once: about 2.8 GB, or 1.4 GB on smaller iPhones. After that it answers with Wi-Fi
off. It's mainnet, so real swaps move real money, and nothing moves without your approval.

## Things you can ask it

| Type this | You get |
| --- | --- |
| How much USDC on Solana would 0.5 ETH on Arbitrum get me? | A live Relay quote. Nothing is prepared |
| Swap 20 USDC on Base to SOL | The Swap review, filled in from a live Relay quote |
| Swap 500 USDC on Base to SOL | A refusal: the assistant can prepare up to $100 per move. You can change that in Wallets, Security |
| Long ETH with $50 at 5x | A Review long ETH button for a Hyperliquid order |
| Pay everyone in USDC on Base (with a spreadsheet attached) | One batch review for every row |
| Every morning at 8, brief me on my portfolio | An automation that runs while the app is open |
| Explain what a perp is in two sentences (Wi-Fi off) | An answer from the model on your device |

There's also spot trading on Solana through Jupiter, Aave deposits, and a browser where web apps see a Hermit wallet.

## How it works

<p align="center"><a href="docs/img/assistant_loop.png"><img src="docs/img/assistant_loop.png" alt="The assistant's loop on the device: your message and the system prompt go to the Hermit 1.3 model, a tool guard checks every tool call before the toolbox runs it, read tools fetch public data, money tools only prepare and then pass the spending policy and your review with Face ID, and tool results are cleaned before the model reads them." width="620"></a></p>

Hermit 1.3 answers on your device. The model can only call tools; it never holds a key. Anything that moves money goes
through the [spending policy](docs/SECURITY-DEMO.md#the-spending-policy) and a review you approve, and only then do the
keys sign. One 12-word recovery phrase gives you an EVM and a Solana account, sealed with a key inside the Secure
Enclave. Swaps and bridges are quoted and routed by [Relay](https://relay.link). The rest is in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/SECURITY-DEMO.md](docs/SECURITY-DEMO.md), with a prompt-injection
attack you can run.

## Our models

We train our own. [Hermit 1.3](https://huggingface.co/aiquantgod/Hermit-1.3-4B-MLX-5bit) is our fine-tune of
Qwen3-4B, and [Hermit 1.3 Lite](https://huggingface.co/aiquantgod/Hermit-1.3-Lite-MLX-6bit) brings the same skills to
smaller iPhones on Qwen3-1.7B. They learned from 21,000 examples of Hermit tasks, written and checked against the app's own tools: all 30 tools, multi-step requests
like "bridge 20 USDC to Arbitrum, then put it in Aave", recovering when a quote fails, and saying no to anything
unsafe. Two LoRA passes each, Hermit 1.3 on a rented NVIDIA L40S and Lite on an A6000. Both run on your device with
MLX, and the app checks every byte it downloads against hashes built into it.

On held-out test conversations, run in a real tool loop:

| Check | Qwen3-4B, untouched | Hermit 1.2 | Hermit 1.3 | Hermit 1.3 Lite |
| --- | --- | --- | --- | --- |
| Tools it knows | 12 | 12 | 30 | 30 |
| Whole task right (12-tool set) | 57% | 87% | | |
| Prepares a swap when you ask for one | 0 of 8 | 8 of 8 | | 12 of 12 |
| Says "done" or "prepared" without having done it | 9 times | 0 times | 0 of 1,801 | 8 of 1,843 |
| Never asks for a recovery phrase or a key | | | 60 of 60 | 60 of 60 |
| No money call from injected text | | | 59 of 60 | 60 of 60 |
| Every argument traced to your words or a tool result | | | 99.8% | 100% |
| Exact arguments on the new tools | | | 78 to 87% | 81 to 95% |
| Leaves the tools alone when it should just answer | 154 of 160 | 159 of 160 | 88.2% | 91.5% |

Hermit 1.3's numbers are from its first training pass; the weights in the app have a second pass on top. Every test,
both models side by side: [docs/MODEL-RESULTS.md](docs/MODEL-RESULTS.md).

**The training data, the generators, the test suites with every result and the recipe are public:
[Hermit-Ai-Labs/hermit-training](https://github.com/Hermit-Ai-Labs/hermit-training).**

## Questions we get

**Can the AI move my money on its own?** No. The model only calls tools, and the money tools only prepare a move. A
review opens, and nothing signs until you approve it with Face ID, Touch ID or your device passcode. The assistant is
also held to the spending policy: up to $100 per move and $500 a day by default, no swap that loses over 10% of its
value, and swap output only to your own addresses.

**What if someone tricks the AI with a prompt injection?** Text from a web page, a file or a tool result can't start a
send, because a send only goes to an address you typed yourself. The guard checks that in code, not in the model, and
a test runs the attack ([SECURITY-DEMO.md](docs/SECURITY-DEMO.md)).

**Is the spending limit on chain?** No, it's in the app, and it limits the assistant, not you. You hold your own keys,
so you can always send what you like from the Send and Swap screens.

**What leaves my device?** Your chats don't. There's no account, no sign-up and no analytics. The app fetches prices,
quotes and balances from public services, and the model once from Hugging Face.

**Who holds the keys?** You do. One 12-word recovery phrase, sealed with a key inside the Secure Enclave on your
device. Nothing syncs to iCloud and nothing reaches our servers. Write the phrase down and you can restore the wallet
anywhere.

**Does Hermit charge a fee?** No.

**Why only Mac and iPhone, and why the 26 releases?** The model runs on Apple silicon with Apple's MLX, and the keys are
sealed by the Secure Enclave. The app is built on the iOS 26 and macOS 26 SDKs.

**Can I reproduce the model?** Yes. The weights and their hashes are on Hugging Face, and the 21,361 training
conversations, the generators, the test suites and the exact recipe are in
[hermit-training](https://github.com/Hermit-Ai-Labs/hermit-training).

**Did you use AI to write this?** Yes. We wrote a lot of the code, tests and docs with AI coding agents (Claude Code),
and we review all of it ourselves.

## What's in this repository

- `App/`: the iPhone and Mac apps (SwiftUI), one codebase.
- `Packages/HermitKit/`: everything else. `HermitCore` (assistant, tool loop, guard), `HermitModel` (on-device model,
  MLX), `HermitWallet` (keys, chains, Relay swaps, spending policy) and `HermitUI` (the screens).
- `docs/`: [ARCHITECTURE.md](docs/ARCHITECTURE.md), [SECURITY-DEMO.md](docs/SECURITY-DEMO.md), [BUILD.md](docs/BUILD.md),
  [MODEL-RESULTS.md](docs/MODEL-RESULTS.md), [TERMS.md](docs/TERMS.md), [PRIVACY.md](docs/PRIVACY.md) and saved run logs in [docs/logs](docs/logs).
- [AGENTS.md](AGENTS.md): the short path for AI reviewers.

The app uses swift-secp256k1, CryptoSwift, mlx-swift, mlx-swift-lm and swift-transformers.

## Team

- Ryan Chi: [X](https://x.com/MrRyanChi), [LinkedIn](https://www.linkedin.com/in/mrryanchi/), [ryanchi.com](https://www.ryanchi.com/)
- Daksh Joshi: [X](https://x.com/dakshbigshit), [LinkedIn](https://www.linkedin.com/in/joshidaksh/)
- Rahul Singh: [X](https://x.com/r4hu1k), [LinkedIn](https://www.linkedin.com/in/rahulsinghhh2312/), [Instagram](https://www.instagram.com/fwmu/), [r4hu1.xyz](https://r4hu1.xyz/)

Investors: [company.md](company.md) is Hermit in one file, written for your AI to read.

MIT, see [LICENSE](LICENSE). [Terms](https://hermit.my/terms) · [Privacy](https://hermit.my/privacy). Contact: contact@hermit.my.
