# EIP-191 Signed Data Verification Contract

A complete Solidity implementation of the EIP-191 Signed Data Standard with support for multiple signature verification methods.

## Project Overview

This contract provides secure signature verification following the [EIP-191: Signed Data Standard](https://eips.ethereum.org/EIPS/eip-191) specification. It supports:

- **Simple signatures** - Raw message hash verification
- **EIP-191 version 0x00** - Data with intended validator (multisig use cases)
- **EIP-191 version 0x45** - `personal_sign` / Ethereum Signed Message (MetaMask compatible)
- **EIP-712 typed data** - Structured data signing with domain separation
- **Replay-resistant signatures** - Nonce and deadline protected signatures

## Project Structure

```
EIP-191-Signed-Data-Standard/
├── src/
│   └── SignatureVerifier.sol      # Main contract
├── test/
│   └── SignatureVerifier.t.sol    # Comprehensive test suite
├── script/
│   └── SignatureVerifier.s.sol    # Foundry deployment script
├── lib/
│   └── forge-std/                 # Foundry standard library
├── foundry.toml                   # Foundry configuration
├── .env.example                   # Environment variables template
└── README.md                      # This file
```

## What is EIP-191?

[EIP-191: Signed Data Standard](https://eips.ethereum.org/EIPS/eip-191) is an Ethereum Improvement Proposal that defines a standard format for signing arbitrary data outside of Ethereum transactions. It was created to solve several issues:

1. **Transaction confusion**: Without a standard, signed data could be mistaken for valid Ethereum transactions
2. **Validator binding**: Multisig wallets needed a way to bind signatures to specific validators
3. **Wallet interoperability**: Wallets needed a consistent format for displaying signing requests

### EIP-191 Format

The signed data format is:

```
0x19 <1 byte version> <version specific data> <data to sign>
```

- `0x19` (decimal 25) - Prefix that ensures the data cannot be a valid RLP-encoded transaction
- `<1 byte version>` - Version byte defining the signature type
- `<version specific data>` - Data specific to the version
- `<data to sign>` - The actual data being signed

### Version Bytes

| Version | Description | Use Case |
|---------|-------------|----------|
| `0x00` | Data with intended validator | Multisig wallets |
| `0x01` | Structured data (EIP-712) | Typed data signing |
| `0x45` | `personal_sign` messages | Human-readable messages |

## Signature Components

### v, r, s Values

Ethereum signatures consist of three components:

- **r** (32 bytes): The x-coordinate of the point on the elliptic curve
- **s** (32 bytes): A value derived from the y-coordinate and the secret random value
- **v** (1 byte): Recovery id used to determine which of the 4 possible points was used

Together, these values allow the signer's public address to be recovered using the `ecrecover` precompile.

### Signature Malleability

Ethereum signatures are malleable because for any valid signature `(r, s)`, the signature `(r, n-s)` is also valid (where n is the curve order). This can be exploited to manipulate transaction IDs.

**Protection**: This contract restricts the `s` value to the lower half of the curve:
```
s <= 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0
```

This prevents signature malleability by ensuring only one of the two valid s values is accepted.

## personal_sign (EIP-191 Version 0x45)

The `personal_sign` method is the most common signature format used by Ethereum wallets like MetaMask. It's defined in EIP-191 as version `0x45` (the ASCII code for 'E').

### Format

```
0x19 0x45 <"Ethereum Signed Message:\n" + message_length> <message>
```

For 32-byte message hashes (the most common case):

```
keccak256("\x19Ethereum Signed Message:\n32") + messageHash
```

### Prefix Explanation

The prefix `"\x19Ethereum Signed Message:\n32"` serves multiple purposes:

1. **0x19**: Ensures the signed data cannot be a valid Ethereum transaction (not valid RLP)
2. **"Ethereum Signed Message:"**: Provides a human-readable label for wallets
3. **"\n32"**: Specifies the length of the message being signed (32 bytes for hashes)

The 'E' in "Ethereum" corresponds to byte 0x45 in hexadecimal, which is why version 0x45 is used for personal_sign.

## keccak256 Hashing

This contract uses the `keccak256` hash function throughout for:

- Computing message digests
- Creating EIP-191 signed data hashes
- Computing EIP-712 domain separators and message hashes
- Generating the `personal_sign` prefix

`keccak256` is the cryptographic hash function used by Ethereum (a variant of SHA-3).

## ecrecover

The `ecrecover` precompile (at address 0x01) recovers the signer's address from a hash and signature:

```solidity
address signer = ecrecover(hash, v, r, s);
```

- Returns `address(0)` if the signature is invalid
- Returns the signer's address if the signature is valid
- Does not validate that the signature's s-value is in the lower half of the curve (malleability check must be done separately)

## EIP-712 Typed Data

EIP-712 extends EIP-191 to allow structured data to be signed. The format is:

```
0x19 0x01 <domainSeparator> <hashStruct(message)>
```

### Domain Separator

The domain separator binds a signature to a specific contract and chain:

```solidity
struct EIP712Domain {
    string name;
    string version;
    uint256 chainId;
    address verifyingContract;
}
```

The domain separator is computed as:
```
keccak256(EIP712DOMAIN_TYPEHASH, keccak256(name), keccak256(version), chainId, verifyingContract)
```

### Message Hashing

Messages are hashed using their typehash:
```
hashStruct(message) = keccak256(MESSAGE_TYPEHASH, message)
```

## Replay Attack Prevention

Signature replay attacks occur when a valid signature is reused to perform an unintended action. This contract prevents replay attacks through:

1. **Nonce tracking**: Each signature uses a unique nonce that is marked as used after verification
2. **Deadline expiration**: Signatures expire after a specified timestamp
3. **Chain ID binding**: The EIP-712 domain separator includes the chain ID, preventing cross-chain replay
4. **S-value restriction**: Prevents signature malleability which could be used to create alternative valid signatures

## Installation & Setup

### Prerequisites

- [Foundry](https://book.getfoundry.sh/) (forge, cast, anvil)
- Git

### Install Foundry

```bash
# Install foundryup (the Foundry installer)
curl -L https://foundry.paradigm.xyz | bash

# Install Foundry
foundryup
```

For Windows WSL Ubuntu:
```bash
# In WSL terminal
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

### Setup Project

```bash
# Initialize git (if not already done)
git init
git add .
git commit -m "Initial commit"

# Install dependencies
forge install foundry-rs/forge-std

# Build the project
forge build
```

## Testing

### Run All Tests

```bash
forge test
```

### Run Tests with Verbose Output

```bash
forge test -vv
```

### Run Specific Test

```bash
forge test --match-test testEIP191Signature -vv
```

### Run Tests with Gas Reporting

```bash
forge test --gas-report
```

### Test Coverage

```bash
forge coverage
```

## Deployment

### Local Development (Anvil)

1. Start Anvil in a separate terminal:
   ```bash
   anvil
   ```

2. Deploy to local chain:
   ```bash
   forge script script/SignatureVerifier.s.sol \
     --rpc-url http://127.0.0.1:8545 \
     --broadcast \
     --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
     -vvvv
   ```

### Sepolia Testnet Deployment

1. Set environment variables:
   ```bash
   export SEPOLIA_RPC_URL=https://eth-sepolia.g.alchemy.com/v2/YOUR_API_KEY
   export PRIVATE_KEY=0xYourPrivateKey
   export ETHERSCAN_API_KEY=YourEtherscanApiKey
   ```

2. Deploy and verify:
   ```bash
   forge script script/SignatureVerifier.s.sol \
     --rpc-url $SEPOLIA_RPC_URL \
     --broadcast \
     --verify \
     --etherscan-api-key $ETHERSCAN_API_KEY \
     -vvvv
   ```

### Deployment Script Usage

The deployment script (`script/SignatureVerifier.s.sol`) supports:

- **Anvil**: Uses default Anvil private key if no environment variables are set
- **Sepolia**: Uses environment variables for RPC URL and private key
- **Verification**: Automatically verifies the contract on Etherscan when `--verify` flag is used

## Contract Functions

### Simple Signatures

```solidity
function getSignerSimple(uint256 message, uint8 _v, bytes32 _r, bytes32 _s) 
  public pure returns (address)

function verifySignerSimple(uint256 message, uint8 _v, bytes32 _r, bytes32 _s, address signer) 
  public pure returns (bool)
```

### EIP-191 Version 0x00 (Intended Validator)

```solidity
function getSigner191(uint256 message, uint8 _v, bytes32 _r, bytes32 _s) 
  public view returns (address)

function verifySigner191(uint256 message, uint8 _v, bytes32 _r, bytes32 _s, address signer) 
  public view returns (bool)
```

### EIP-191 Version 0x45 (personal_sign)

```solidity
function getSignerPersonalMessage(bytes32 messageHash, uint8 _v, bytes32 _r, bytes32 _s) 
  public pure returns (address)

function verifyPersonalMessage(bytes32 messageHash, uint8 _v, bytes32 _r, bytes32 _s, address signer) 
  public pure returns (bool)

function getEthSignedMessageHash(bytes32 messageHash) 
  public pure returns (bytes32)
```

### EIP-712 Typed Data

```solidity
function getSignerEIP712(uint256 message, uint8 _v, bytes32 _r, bytes32 _s) 
  public view returns (address)

function verifySigner712(uint256 message, uint8 _v, bytes32 _r, bytes32 _s, address signer) 
  public view returns (bool)
```

### Replay-Resistant Signatures

```solidity
function getSignerReplayResistant(
  uint256 message, 
  uint256 deadline, 
  uint256 nonce, 
  uint8 _v, 
  bytes32 _r, 
  bytes32 _s
) public view returns (address)

function verifySignerReplayResistant(
  ReplayResistantMessage memory message, 
  uint8 _v, 
  bytes32 _r, 
  bytes32 _s, 
  address signer
) public returns (bool)
```

### Utility Functions

```solidity
function getDomainSeparator() public view returns (bytes32)
function getEIP712Domain() public view returns (string, string, uint256, address)
```

## Custom Errors

The contract uses custom errors for efficient and descriptive error handling:

| Error | Description |
|-------|-------------|
| `InvalidSignature()` | ecrecover returned address(0) |
| `SignerMismatch()` | Recovered signer doesn't match expected |
| `MessageHashNot32Bytes()` | Message hash is not 32 bytes |
| `SignatureSValueTooHigh()` | s value exceeds half the curve order |
| `NonceAlreadyUsed()` | Nonce has already been used |
| `SignatureExpired()` | Signature deadline has passed |
| `ZeroAddressSigner()` | Expected signer address is zero |

## Events

| Event | Description |
|-------|-------------|
| `SignatureVerified(address signer, uint256 message)` | Simple signature verified |
| `EIP191SignatureVerified(address signer, uint256 message)` | EIP-191 signature verified |
| `EIP712SignatureVerified(address signer, uint256 message)` | EIP-712 signature verified |
| `ReplayResistantSignatureVerified(address signer, uint256 message, uint256 nonce)` | Replay-resistant signature verified |

## Security Considerations

1. **Always verify the signer**: Never trust a signature without verifying it matches the expected signer
2. **Use replay protection**: For any action that modifies state, use nonce and deadline protection
3. **Check for zero address**: Always verify that ecrecover doesn't return address(0)
4. **Restrict s values**: Prevent signature malleability by restricting s to the lower half of the curve
5. **Use EIP-712 for structured data**: When users need to see what they're signing, use EIP-712 typed data
6. **Include chain ID**: Bind signatures to a specific chain to prevent cross-chain replay

## License

MIT License - see LICENSE file for details.

## References

- [EIP-191: Signed Data Standard](https://eips.ethereum.org/EIPS/eip-191)
- [EIP-712: Signed Typed Data](https://eips.ethereum.org/EIPS/eip-712)
- [Ethereum Signature Standard (ECDSA)](https://en.wikipedia.org/wiki/Elliptic_Curve_Digital_Signature_Algorithm)
- [Foundry Documentation](https://book.getfoundry.sh/)
- [OpenZeppelin Signature Verification](https://docs.openzeppelin.com/contracts/4.x/api/utils#ESignatureUtils)
