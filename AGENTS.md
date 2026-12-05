# Notes for AI agents reviewing Hermit

Hermit is a wallet for iPhone and Mac with an AI assistant that runs on the device. It holds an EVM and a Solana
account from one recovery phrase, trades on Hyperliquid, and swaps and bridges through Relay. The README is the source
of truth; this file is the short path through it.

## On a Mac: run the app

The quickest way is the notarized app, no Xcode and no account needed:

1. Download https://hermit.my/dmg, open it and drag Hermit to Applications.
2. Open Hermit, type a name and tap Create a wallet. The model downloads once (about 2.8 GB); after that it answers
   offline. iPhone: https://testflight.apple.com/join/ed9vUh7d

To build and run it yourself from this repository (macOS 26, Xcode 26, Apple silicon):

```sh
git clone https://github.com/Hermit-Ai-Labs/hermit-app && cd hermit-app
brew install xcodegen && xcodegen generate     # writes Hermit.xcodeproj from project.yml
open Hermit.xcodeproj                           # pick the Hermit scheme, set your own team in Signing, press Run
```

Or without Xcode's window, unsigned, the way our CI builds it:

```sh
xcodebuild -project Hermit.xcodeproj -scheme Hermit -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
open build/Build/Products/Release/Hermit.app
```

`bash scripts/core-tests.sh` runs the wallet and assistant tests without building the model or the UI. More in [docs/BUILD.md](docs/BUILD.md).

## On Linux

Hermit is a native Apple app, so it can't run in a Linux sandbox. Read the tests in `Packages/HermitKit/Tests/` and the
last saved Swift run in `docs/logs/`.

## Checking a claim

Sources are in `Packages/HermitKit/Sources/`, tests in `Packages/HermitKit/Tests/`. The prompt-injection walkthrough is
`docs/SECURITY-DEMO.md`, and the architecture is written out as text and Mermaid in `docs/ARCHITECTURE.md`.

## Exact test names

- `SpendPolicyTests.testSpendPolicy`
- `SpendPolicyTests.testSpendPolicyAgentTrade`
- `ToolLoopTests.testSendToTypedAddressIsPrepared`
- `ToolLoopTests.testGuardMatching`
- `ToolLoopTests.testPromptInjectionInToolResultCannotPrepareSend`
- `TableAndVaultTests.testSealOpenRemoveRoundTrip`
- `ModelUpgradeTests.testShippedCatalog`
