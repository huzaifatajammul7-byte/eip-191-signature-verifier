// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title MyNFT
 * @author AppJet
 * @notice A production-minded ERC-721 NFT collection.
 *
 * Design decisions
 * ----------------
 * - Standard: OpenZeppelin `ERC721` with `Ownable` access control and `ReentrancyGuard` on every
 *   function that moves ETH or mints. Per-token metadata lives in a `mapping` and changes are
 *   announced with the ERC-4906 `MetadataUpdate` event so marketplaces refresh their cache.
 * - Token IDs are sequential and start at 1. They are never reused because tokens cannot be burned,
 *   which keeps `tokenURI` and off-chain indexing deterministic.
 * - Supply is capped by an immutable `maxSupply` chosen at deploy time, bounded by `HARD_CAP` so an
 *   accidental huge (or zero) value cannot be deployed.
 * - `mintPrice` is immutable: a price change would need a redeploy, which is the safest default for
 *   collectors (the price can never be raised on an existing collection).
 * - Minting is payable (`mint`) *and* owner-only (`ownerMint`, free airdrops). The payable path is
 *   gated by `saleActive`, so the owner decides when the public sale opens.
 * - ETH accounting follows checks-effects-interactions: state is written and the NFT is minted
 *   before any refund/withdrawal transfer, and every transferring function is `nonReentrant`.
 * - All failures use custom errors (cheap, typed, and easy to decode in traces).
 */
contract MyNFT is ERC721, IERC4906, Ownable, ReentrancyGuard {
    using Strings for uint256;
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    /// @notice Thrown when a mint would push the collection above `maxSupply`.
    /// @param maxSupply The collection cap.
    /// @param minted Amount already minted.
    /// @param requested Amount the caller tried to mint.
    error MaxSupplyExceeded(uint256 maxSupply, uint256 minted, uint256 requested);

    /// @notice Thrown when the constructor receives a zero supply cap.
    error InvalidMaxSupply(uint256 maxSupply);

    /// @notice Thrown when the requested cap is above the hard cap.
    error MaxSupplyAboveHardCap(uint256 maxSupply, uint256 hardCap);

    /// @notice Thrown when `msg.value` is lower than the total cost of the mint.
    error InsufficientPayment(uint256 required, uint256 sent);

    /// @notice Thrown when a mint sent too much ETH and the surplus could not be returned.
    error RefundFailed(address to, uint256 amount);

    /// @notice Thrown when the public sale is closed.
    error SaleNotActive();

    /// @notice Thrown when a mint quantity of zero is requested.
    error InvalidQuantity();

    /// @notice Thrown when an address parameter is the zero address.
    error InvalidRecipient();

    /// @notice Thrown when an empty base URI would be stored.
    error EmptyBaseURI();

    /// @notice Thrown when there is no ETH to withdraw.
    error NoFundsToWithdraw();

    /// @notice Thrown when the ETH transfer out of the contract fails.
    error WithdrawFailed(address to, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    /// @notice Emitted for every token minted (paid mint and owner mint alike).
    /// @param to Receiver of the token.
    /// @param tokenId Newly minted token id.
    /// @param pricePaid ETH paid for this token (0 for owner mints).
    event NFTMinted(address indexed to, uint256 indexed tokenId, uint256 pricePaid);

    /// @notice Emitted when the shared metadata base URI changes.
    event BaseURIUpdated(string newBaseURI);

    /// @notice Emitted when a single token gets its own metadata URI.
    event TokenURIUpdated(uint256 indexed tokenId, string newTokenURI);

    /// @notice Emitted when the public sale is opened or closed.
    event SaleStatusUpdated(bool active);

    /// @notice Emitted when collected ETH leaves the contract.
    event Withdrawn(address indexed to, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                              IMMUTABLES / STATE
    //////////////////////////////////////////////////////////////*/

    /// @notice Absolute upper bound for the constructor's `maxSupply_` argument.
    uint256 public constant HARD_CAP = 20_000;

    /// @dev ERC-4906 (Metadata Update Extension) interface id.
    ///      It cannot be derived with `type(IERC4906).interfaceId` because that interface declares
    ///      events only, so the id published by the standard is used directly.
    bytes4 private constant INTERFACE_ID_ERC4906 = 0x49064906;

    /// @notice Maximum number of tokens that can ever exist. Immutable, set at deploy time.
    uint256 public immutable maxSupply;

    /// @notice Price of one token in wei. Immutable; 0 means the public mint is free.
    uint256 public immutable mintPrice;

    /// @dev Next token id to mint. Token ids start at 1, so `_nextTokenId - 1 == totalMinted()`.
    uint256 private _nextTokenId = 1;

    /// @dev Shared metadata prefix; `tokenURI` falls back to `_baseTokenURI + tokenId`.
    string private _baseTokenURI;

    /// @dev Per-token metadata URI. When set it fully replaces `_baseTokenURI + tokenId`.
    mapping(uint256 tokenId => string) private _tokenURIs;

    /// @notice Whether the payable public `mint` is open. Owner controlled.
    bool public saleActive;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @param name_ ERC-721 collection name.
     * @param symbol_ ERC-721 collection symbol.
     * @param mintPrice_ Price per token in wei (0 for a free public mint).
     * @param maxSupply_ Hard supply cap, must be > 0 and <= `HARD_CAP`.
     * @param baseTokenURI_ Metadata prefix, e.g. `ipfs://<CID>/`. Must be non-empty.
     * @param initialOwner Address that receives ownership (mint/withdraw/admin rights).
     */
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 mintPrice_,
        uint256 maxSupply_,
        string memory baseTokenURI_,
        address initialOwner
    ) ERC721(name_, symbol_) Ownable(initialOwner) {
        if (maxSupply_ == 0) revert InvalidMaxSupply(maxSupply_);
        if (maxSupply_ > HARD_CAP) revert MaxSupplyAboveHardCap(maxSupply_, HARD_CAP);
        if (bytes(baseTokenURI_).length == 0) revert EmptyBaseURI();

        mintPrice = mintPrice_;
        maxSupply = maxSupply_;
        _baseTokenURI = baseTokenURI_;
    }

    /*//////////////////////////////////////////////////////////////
                             MINTING
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Buy `quantity` tokens from the public sale.
     * @dev Charges `mintPrice * quantity`; any surplus ETH is refunded to the caller.
     *      Minting uses `_safeMint`, so contract recipients must implement `onERC721Received`.
     * @param quantity Number of tokens to mint, must be > 0 and fit within the supply cap.
     * @return firstTokenId Token id of the first token minted in this call.
     */
    function mint(uint256 quantity) external payable nonReentrant returns (uint256 firstTokenId) {
        if (!saleActive) revert SaleNotActive();
        if (quantity == 0) revert InvalidQuantity();

        _requireSupply(quantity);

        uint256 cost = mintPrice * quantity;
        if (msg.value < cost) revert InsufficientPayment(cost, msg.value);

        firstTokenId = _mintBatch(msg.sender, quantity, mintPrice);

        // Effects and token transfers are complete before ETH moves back out.
        uint256 refund = msg.value - cost;
        if (refund > 0) {
            (bool ok,) = payable(msg.sender).call{value: refund}("");
            if (!ok) revert RefundFailed(msg.sender, refund);
        }
    }

    /**
     * @notice Owner-only free mint, used for airdrops, team allocations and marketing.
     * @dev Works even while the public sale is closed. Still respects `maxSupply`.
     * @param to Receiver of the tokens.
     * @param quantity Number of tokens to mint, must be > 0.
     * @return firstTokenId Token id of the first token minted in this call.
     */
    function ownerMint(address to, uint256 quantity)
        external
        nonReentrant
        onlyOwner
        returns (uint256 firstTokenId)
    {
        if (to == address(0)) revert InvalidRecipient();
        if (quantity == 0) revert InvalidQuantity();

        _requireSupply(quantity);

        firstTokenId = _mintBatch(to, quantity, 0);
    }

    /*//////////////////////////////////////////////////////////////
                          ADMIN / CONFIGURATION
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Open or close the payable public mint.
     * @param active `true` to open the sale, `false` to close it.
     */
    function setSaleActive(bool active) external onlyOwner {
        saleActive = active;
        emit SaleStatusUpdated(active);
    }

    /**
     * @notice Replace the shared metadata base URI used by tokens without their own URI.
     * @param newBaseURI New prefix, e.g. `ipfs://<CID>/`. Must be non-empty.
     */
    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        if (bytes(newBaseURI).length == 0) revert EmptyBaseURI();
        _baseTokenURI = newBaseURI;
        emit BaseURIUpdated(newBaseURI);

        // ERC-4906: every token whose metadata is derived from the base URI just changed.
        if (_nextTokenId > 1) {
            emit BatchMetadataUpdate(1, _nextTokenId - 1);
        }
    }

    /**
     * @notice Give one token its own metadata URI (overrides the base URI for that token).
     * @dev Reverts if the token does not exist (OpenZeppelin `ERC721NonexistentToken`).
     * @param tokenId Existing token id.
     * @param newTokenURI Full metadata URI for the token (IPFS gateway URL or `ipfs://` URI).
     */
    function setTokenURI(uint256 tokenId, string calldata newTokenURI) external onlyOwner {
        _requireOwned(tokenId);
        _tokenURIs[tokenId] = newTokenURI;

        emit TokenURIUpdated(tokenId, newTokenURI);
        // ERC-4906: tells marketplaces and wallets that this token's metadata changed.
        emit MetadataUpdate(tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                             WITHDRAWALS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Send the whole contract balance to the current owner.
     * @dev `nonReentrant` + interactions-last. Reverts when the balance is zero.
     */
    function withdraw() external nonReentrant onlyOwner {
        _withdrawTo(payable(owner()));
    }

    /**
     * @notice Send the whole contract balance to an explicit address (e.g. a treasury multisig).
     * @param to Destination of the funds, must not be the zero address.
     */
    function withdrawTo(address payable to) external nonReentrant onlyOwner {
        if (to == address(0)) revert InvalidRecipient();
        _withdrawTo(to);
    }

    /*//////////////////////////////////////////////////////////////
                               VIEWS
    //////////////////////////////////////////////////////////////*/

    /// @notice Total number of tokens minted so far.
    function totalMinted() external view returns (uint256) {
        return _nextTokenId - 1;
    }

    /// @notice Token id that the next mint will use.
    function nextTokenId() external view returns (uint256) {
        return _nextTokenId;
    }

    /// @notice How many tokens can still be minted before `maxSupply` is reached.
    function remainingSupply() external view returns (uint256) {
        uint256 minted = _nextTokenId - 1;
        return minted >= maxSupply ? 0 : maxSupply - minted;
    }

    /// @notice The shared metadata prefix currently in use.
    function baseURI() external view returns (string memory) {
        return _baseTokenURI;
    }

    /// @notice ETH price of a single token in wei.
    function price() external view returns (uint256) {
        return mintPrice;
    }

    /// @notice Cost in wei of minting `quantity` tokens in one transaction.
    function totalCost(uint256 quantity) external view returns (uint256) {
        return mintPrice * quantity;
    }

    /*//////////////////////////////////////////////////////////////
                          INTERNAL HELPERS
    //////////////////////////////////////////////////////////////*/

    /// @dev Reverts with `MaxSupplyExceeded` when `quantity` cannot fit under `maxSupply`.
    function _requireSupply(uint256 quantity) private view {
        uint256 minted = _nextTokenId - 1;
        if (minted + quantity > maxSupply) revert MaxSupplyExceeded(maxSupply, minted, quantity);
    }

    /**
     * @dev Mints `quantity` sequential token ids to `to` using `_safeMint`.
     *      Callers must have validated `quantity` (non-zero, within supply).
     * @return firstTokenId The first token id minted.
     */
    function _mintBatch(address to, uint256 quantity, uint256 pricePaid) private returns (uint256 firstTokenId) {
        firstTokenId = _nextTokenId;

        for (uint256 i = 0; i < quantity; ++i) {
            uint256 tokenId = _nextTokenId++;
            emit NFTMinted(to, tokenId, pricePaid);
            // Safe mint checks contract recipients via `onERC721Received`; the log above is
            // emitted first so indexers see the token before the receiver callback runs.
            _safeMint(to, tokenId);
        }
    }

    /// @dev Sends the full ETH balance to `to`, reverting with a custom error on failure.
    function _withdrawTo(address payable to) private {
        uint256 balance = address(this).balance;
        if (balance == 0) revert NoFundsToWithdraw();

        (bool ok,) = to.call{value: balance}("");
        if (!ok) revert WithdrawFailed(to, balance);

        emit Withdrawn(to, balance);
    }

    /*//////////////////////////////////////////////////////////////
                          REQUIRED OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Metadata URI for `tokenId`: the per-token URI when set, otherwise `baseURI + tokenId`.
     * @dev Reverts for non-existent tokens (inherited `_requireOwned` check).
     */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        // An explicit per-token URI always wins over the shared base URI.
        string memory customURI = _tokenURIs[tokenId];
        if (bytes(customURI).length > 0) {
            return customURI;
        }

        return string.concat(_baseTokenURI, tokenId.toString());
    }

    /// @notice ERC-165 interface support, including `IERC721Metadata` and `IERC4906`.
    function supportsInterface(bytes4 interfaceId) public view override(ERC721, IERC165) returns (bool) {
        return interfaceId == INTERFACE_ID_ERC4906 || super.supportsInterface(interfaceId);
    }

    /// @dev Feeds `ERC721.tokenURI` with the configurable shared prefix.
    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }
}
