// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import "forge-std/Script.sol";
import "../src/SignatureVerifier.sol";

/// @title SignatureVerifierDeploy
/// @dev Foundry deployment script for SignatureVerifier contract
///
/// Usage:
///   # Local development with Anvil:
///   anvil &
///   forge script script/SignatureVerifier.s.sol --rpc-url http://127.0.0.1:8545 --broadcast -vvvv
///
///   # Sepolia testnet deployment:
///   forge script script/SignatureVerifier.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast --verify --etherscan-api-key $ETHERSCAN_API_KEY -vvvv
///
/// Environment Variables:
///   SEPOLIA_RPC_URL  - RPC URL for Sepolia testnet
///   ETHERSCAN_API_KEY - Etherscan API key for contract verification
///   PRIVATE_KEY      - Private key for deployment account (optional, uses default if not set)
contract SignatureVerifierDeploy is Script {
    function run() external {
        // Determine which network to deploy to
        string memory rpcUrl = vm.envString("SEPOLIA_RPC_URL");

        // If SEPOLIA_RPC_URL is not set, assume local Anvil/RPC URL from env or default
        if (bytes(rpcUrl).length == 0) {
            // Try to get RPC_URL from environment, fallback to Anvil default
            try vm.envString("RPC_URL") returns (string memory rpc) {
                rpcUrl = rpc;
            } catch {
                rpcUrl = "http://127.0.0.1:8545";
            }
        }

        // Get the deployer private key from environment or use default Anvil key
        address deployer = vm.envAddress("DEPLOYER_ADDRESS");
        uint256 privateKey;

        if (deployer != address(0)) {
            privateKey = vm.envUint("PRIVATE_KEY");
        } else {
            // Default Anvil private key (account #0)
            privateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
            deployer = vm.addr(privateKey);
        }

        // Start broadcasting
        vm.startBroadcast(privateKey);

        // Deploy the SignatureVerifier contract
        SignatureVerifier verifier = new SignatureVerifier();

        // Log deployment details using console2
        console2.log("===========================================");
        console2.log("SignatureVerifier Deployed");
        console2.log("===========================================");
        console2.log("Deployer: ", vm.toString(deployer));
        console2.log("Contract Address: ", vm.toString(address(verifier)));
        console2.log("Chain ID: ", vm.toString(block.chainid));
        console2.log("===========================================");
        console2.log("");
        console2.log("Contract Functions:");
        console2.log("  - getSignerSimple(uint256,uint8,bytes32,bytes32) -> address");
        console2.log("  - verifySignerSimple(uint256,uint8,bytes32,bytes32,address) -> bool");
        console2.log("  - getSigner191(uint256,uint8,bytes32,bytes32) -> address");
        console2.log("  - verifySigner191(uint256,uint8,bytes32,bytes32,address) -> bool");
        console2.log("  - getSignerPersonalMessage(bytes32,uint8,bytes32,bytes32) -> address");
        console2.log("  - verifyPersonalMessage(bytes32,uint8,bytes32,bytes32,address) -> bool");
        console2.log("  - getEthSignedMessageHash(bytes32) -> bytes32");
        console2.log("  - getSignerEIP712(uint256,uint8,bytes32,bytes32) -> address");
        console2.log("  - verifySigner712(uint256,uint8,bytes32,bytes32,address) -> bool");
        console2.log("  - getSignerReplayResistant(uint256,uint256,uint256,uint8,bytes32,bytes32) -> address");
        console2.log("  - verifySignerReplayResistant(ReplayResistantMessage,uint8,bytes32,bytes32,address) -> bool");
        console2.log("  - getDomainSeparator() -> bytes32");
        console2.log("  - getEIP712Domain() -> (string,string,uint256,address)");
        console2.log("===========================================");
        console2.log("");
        console2.log("Immutable/Constant Values:");
        console2.log("  i_domain_separator: ", vm.toString(verifier.i_domain_separator()));
        console2.log("  MESSAGE_TYPEHASH: ", vm.toString(verifier.MESSAGE_TYPEHASH()));
        console2.log("  REPLAY_RESISTANT_MESSAGE_TYPEHASH: ", vm.toString(verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH()));
        console2.log("===========================================");

        vm.stopBroadcast();
    }
}
