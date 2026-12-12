# Chainlink CCIP Cross-Chain Messaging (Foundry)

Educational implementation of **cross-chain messaging and optional token transfer** using **Chainlink CCIP** and Foundry.

> **Important**  
> Local / mock tests only verify contract logic. They do **not** prove real cross-chain delivery.  
> Real cross-chain execution requires deployment to supported CCIP networks and interaction with the official Chainlink CCIP Router.

## What is Chainlink CCIP?

**CCIP** (Cross-Chain Interoperability Protocol) is Chainlink’s standard for secure cross-chain messaging and token transfers. It provides:

- Arbitrary message passing between supported blockchains
- Token transfers with messaging
- Decentralized oracle network security + risk management network
- Standardized interfaces (`IRouterClient`, `CCIPReceiver`, `Client` library)

## Why cross-chain interoperability?

Smart contracts are siloed per chain. Bridges and messaging protocols enable:

- Unified liquidity
- Cross-chain governance / state sync
- Multi-chain applications without custom bridge code

CCIP is designed to reduce the need for teams to build and maintain their own bridge infrastructure.

## How CCIP works (high level)

```
Source chain                     Destination chain
─────────────                    ─────────────────
CCIPSender                       CCIPReceiver
    │                                 ▲
    │  EVM2AnyMessage                 │  Any2EVMMessage
    ▼                                 │
CCIP Router  ────── CCIP Network ─────┘
```

1. Sender builds an `EVM2AnyMessage` (receiver, data, tokenAmounts, feeToken, extraArgs).
2. Sender pays the fee (native or LINK) and calls `router.ccipSend(...)`.
3. CCIP network finalizes and delivers the message.
4. Destination Router calls `ccipReceive` on the receiver contract.
5. Receiver validates source chain + sender and processes the payload.

## Key concepts

| Concept              | Description                                              |
|----------------------|----------------------------------------------------------|
| Chain Selector       | Unique `uint64` ID for each supported chain              |
| Router               | On-chain entry/exit point for CCIP on each chain         |
| Message ID           | Unique `bytes32` identifier for a CCIP message           |
| Fee token            | Native gas token or LINK                                 |
| ExtraArgs            | Gas limit (and future options) for destination execution |

## Project structure

```
ccip-project/
├── src/
│   ├── CCIPSender.sol
│   ├── CCIPReceiverContract.sol
│   └── interfaces/
│       ├── Client.sol
│       ├── IRouterClient.sol
│       ├── IAny2EVMMessageReceiver.sol
│       └── CCIPReceiver.sol
├── test/
│   ├── CCIPSender.t.sol
│   ├── CCIPReceiver.t.sol
│   └── mocks/
│       ├── MockRouter.sol
│       └── MockLINK.sol
├── script/
│   └── DeployCCIP.s.sol
├── foundry.toml
├── remappings.txt
├── .env.example
└── README.md
```

## Security features implemented

- Only owner can send messages / change config
- Destination chain allowlist + router support check
- Source chain + sender allowlists on receiver
- Replay protection via `processedMessages[messageId]`
- Only the CCIP Router can call `ccipReceive`
- SafeERC20 for token movements
- Reentrancy guards on send / receive paths
- Fee validation and excess native refund
- No arbitrary external calls from the receiver payload

## Setup

```bash
cd ccip-project

forge install OpenZeppelin/openzeppelin-contracts
forge install foundry-rs/forge-std

cp .env.example .env
# Fill PRIVATE_KEY, CCIP_ROUTER, LINK_TOKEN, RPC URLs
# Always verify router & chain selector addresses on official Chainlink docs
```

## Build & Test (local mocks)

```bash
forge build
forge test
forge test -vvv
```

These tests use `MockRouter` and simulate delivery in a single EVM.  
**They do not prove real cross-chain finality or CCIP network behaviour.**

## Deployment

### Local Anvil (mock router)

You can deploy against a mock router for local experimentation, or point at a real testnet router.

```bash
anvil
source .env
forge script script/DeployCCIP.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --broadcast -vvvv
```

### Sepolia (real CCIP)

1. Confirm current Sepolia CCIP Router and LINK addresses on:  
   https://docs.chain.link/ccip/supported-networks  
2. Set them in `.env` as `CCIP_ROUTER` and `LINK_TOKEN`.  
3. Deploy:

```bash
source .env
forge script script/DeployCCIP.s.sol \
  --rpc-url $SEPOLIA_RPC_URL \
  --broadcast \
  --verify \
  -vvvv
```

4. On the destination chain, deploy the receiver (or use the same script with the destination router) and allowlist the source chain selector + sender address.

## Testing real cross-chain messages

1. Deploy Sender on source chain (e.g. Sepolia).
2. Deploy Receiver on destination chain (e.g. another CCIP-supported testnet).
3. On Receiver: `allowlistSourceChain(sourceSelector, true)` and `allowlistSender(senderAddress, true)`.
4. On Sender: `allowlistDestinationChain(destSelector, true)`.
5. Fund Sender (or owner) with native token or LINK for fees.
6. Call `sendMessagePayNative` or `sendMessagePayLINK`.
7. Wait for CCIP finality (not instantaneous). Monitor via Chainlink CCIP Explorer.
8. Check `lastReceivedText` / events on the Receiver.

## Commands

```bash
forge install OpenZeppelin/openzeppelin-contracts
forge install foundry-rs/forge-std
forge build
forge test
anvil
forge script script/DeployCCIP.s.sol --rpc-url http://127.0.0.1:8545 --broadcast
forge script script/DeployCCIP.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast --verify
```

## License

MIT
