// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {CCIPSender} from "../src/CCIPSender.sol";
import {CCIPReceiverContract} from "../src/CCIPReceiverContract.sol";

/**
 * @title DeployCCIP
 * @notice Deploys CCIPSender and CCIPReceiverContract.
 *
 * Environment variables:
 *   PRIVATE_KEY
 *   CCIP_ROUTER          – official CCIP Router address for the target chain
 *   LINK_TOKEN           – LINK token address on the target chain
 *   DESTINATION_CHAIN_SELECTOR (optional, for allowlisting)
 *
 * Example Sepolia addresses (verify against current Chainlink docs before use):
 *   Router:  0x0BF3dE8c5D3e8C2C6b0b0b0b0b0b0b0b0b0b0b0  (replace with real)
 *   LINK:    0x779877A7B0D9E8603169DdbD7836e478b4624789
 *
 * NEVER hardcode private keys.
 */
contract DeployCCIP is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address router = vm.envAddress("CCIP_ROUTER");
        address linkToken = vm.envAddress("LINK_TOKEN");

        address deployer = vm.addr(deployerPrivateKey);
        console2.log("Deployer:", deployer);
        console2.log("Router:", router);
        console2.log("LINK:", linkToken);

        vm.startBroadcast(deployerPrivateKey);

        CCIPSender sender = new CCIPSender(router, linkToken);
        console2.log("CCIPSender deployed:", address(sender));

        CCIPReceiverContract receiver = new CCIPReceiverContract(router);
        console2.log("CCIPReceiver deployed:", address(receiver));

        // Optional: allowlist a destination chain if provided
        try vm.envUint("DESTINATION_CHAIN_SELECTOR") returns (uint256 selector) {
            sender.allowlistDestinationChain(uint64(selector), true);
            console2.log("Allowlisted destination chain selector:", selector);
        } catch {}

        // Optional: allowlist source chain + this sender on the receiver (same-chain demo)
        try vm.envUint("SOURCE_CHAIN_SELECTOR") returns (uint256 srcSelector) {
            receiver.allowlistSourceChain(uint64(srcSelector), true);
            receiver.allowlistSender(address(sender), true);
            console2.log("Allowlisted source chain + sender on receiver");
        } catch {}

        vm.stopBroadcast();

        console2.log("");
        console2.log("=== Deployment complete ===");
        console2.log("CCIP_SENDER=", address(sender));
        console2.log("CCIP_RECEIVER=", address(receiver));
    }
}
