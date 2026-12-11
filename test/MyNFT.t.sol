// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {MyNFT} from "../src/MyNFT.sol";

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Metadata} from "@openzeppelin/contracts/token/ERC721/extensions/IERC721Metadata.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ERC721Holder} from "@openzeppelin/contracts/token/ERC721/utils/ERC721Holder.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/*//////////////////////////////////////////////////////////////////////////////
                            HELPER CONTRACTS
//////////////////////////////////////////////////////////////////////////////*/

/// @dev Contract recipient that correctly implements the ERC-721 receiver hook.
contract GoodReceiver is ERC721Holder {
    function buy(MyNFT nft, uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }
}

/// @dev Contract recipient WITHOUT the receiver hook: `_safeMint` must reject it.
///      The reverting fallback makes the missing hook fail with empty returndata, which is
///      exactly the case OpenZeppelin maps to `ERC721InvalidReceiver`.
contract BadReceiver {
    function buy(MyNFT nft, uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }

    fallback() external payable {
        revert();
    }
}

/// @dev Re-enters `mint` from inside the `onERC721Received` callback.
contract ReentrantMinter is IERC721Receiver {
    MyNFT public immutable nft;
    bool private _attacking;

    constructor(MyNFT nft_) {
        nft = nft_;
    }

    receive() external payable {}

    function attack(uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        if (!_attacking) {
            _attacking = true;
            nft.mint{value: nft.price()}(1); // must revert: reentrancy guard is active
        }
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @dev Can mint but cannot receive ETH back (no receive/fallback), so refunds fail.
contract NoReceiveMinter is IERC721Receiver {
    function buy(MyNFT nft, uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }

    /// @dev Accepts the token but has no `receive`/`fallback`, so ETH refunds must fail.
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

/*//////////////////////////////////////////////////////////////////////////////
                                  TEST SUITE
//////////////////////////////////////////////////////////////////////////////*/

contract MyNFTTest is Test {
    MyNFT internal nft;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    string internal constant NAME = "AppJet Genesis";
    string internal constant SYMBOL = "AJG";
    uint256 internal constant PRICE = 0.05 ether;
    uint256 internal constant MAX_SUPPLY = 5;
    string internal constant BASE_URI = "ipfs://bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi/";
    string internal constant TOKEN_ONE_URI = "ipfs://QmCustomMetadata/1.json";

    // Mirrors of the contract events, so `vm.expectEmit` can assert them.
    event NFTMinted(address indexed to, uint256 indexed tokenId, uint256 pricePaid);
    event BaseURIUpdated(string newBaseURI);
    event TokenURIUpdated(uint256 indexed tokenId, string newTokenURI);
    event SaleStatusUpdated(bool active);
    event Withdrawn(address indexed to, uint256 amount);

    function setUp() public {
        nft = new MyNFT(NAME, SYMBOL, PRICE, MAX_SUPPLY, BASE_URI, owner);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              INTERNAL HELPERS
    //////////////////////////////////////////////////////////////*/

    function _openSale() internal {
        vm.prank(owner);
        nft.setSaleActive(true);
    }

    function _mintAs(address buyer, uint256 quantity) internal returns (uint256 firstTokenId) {
        vm.prank(buyer);
        firstTokenId = nft.mint{value: PRICE * quantity}(quantity);
    }

    /*//////////////////////////////////////////////////////////////
                       1. DEPLOYMENT / CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    function test_MetadataIsSet() public view {
        assertEq(nft.name(), NAME);
        assertEq(nft.symbol(), SYMBOL);
    }

    function test_InitialState() public view {
        assertEq(nft.owner(), owner);
        assertEq(nft.maxSupply(), MAX_SUPPLY);
        assertEq(nft.mintPrice(), PRICE);
        assertEq(nft.price(), PRICE);
        assertEq(nft.baseURI(), BASE_URI);
        assertEq(nft.totalMinted(), 0);
        assertEq(nft.nextTokenId(), 1);
        assertEq(nft.remainingSupply(), MAX_SUPPLY);
        assertEq(nft.HARD_CAP(), 20_000);
        assertFalse(nft.saleActive());
        assertEq(address(nft).balance, 0);
    }

    function test_SupportsExpectedInterfaces() public view {
        assertTrue(nft.supportsInterface(type(IERC165).interfaceId));
        assertTrue(nft.supportsInterface(type(IERC721).interfaceId));
        assertTrue(nft.supportsInterface(type(IERC721Metadata).interfaceId));
        assertTrue(nft.supportsInterface(0x49064906)); // IERC4906 (metadata update)
        assertFalse(nft.supportsInterface(0xffffffff));
    }

    function test_TotalCostIsPriceTimesQuantity() public view {
        assertEq(nft.totalCost(0), 0);
        assertEq(nft.totalCost(1), PRICE);
        assertEq(nft.totalCost(MAX_SUPPLY), PRICE * MAX_SUPPLY);
    }

    function test_RevertWhen_MaxSupplyIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(MyNFT.InvalidMaxSupply.selector, 0));
        new MyNFT(NAME, SYMBOL, PRICE, 0, BASE_URI, owner);
    }

    function test_RevertWhen_MaxSupplyAboveHardCap() public {
        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyAboveHardCap.selector, 20_001, 20_000));
        new MyNFT(NAME, SYMBOL, PRICE, 20_001, BASE_URI, owner);
    }

    function test_RevertWhen_BaseURIIsEmpty() public {
        vm.expectRevert(MyNFT.EmptyBaseURI.selector);
        new MyNFT(NAME, SYMBOL, PRICE, MAX_SUPPLY, "", owner);
    }

    function test_RevertWhen_OwnerIsZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new MyNFT(NAME, SYMBOL, PRICE, MAX_SUPPLY, BASE_URI, address(0));
    }

    function test_ConstructorAcceptsFreeMintPrice() public {
        MyNFT free = new MyNFT(NAME, SYMBOL, 0, 1, BASE_URI, owner);
        assertEq(free.mintPrice(), 0);
        assertEq(free.owner(), owner);
    }

    /*//////////////////////////////////////////////////////////////
                           2. MINTING (PAID)
    //////////////////////////////////////////////////////////////*/

    function test_MintTransfersOwnershipAndUpdatesState() public {
        _openSale();
        uint256 firstId = _mintAs(alice, 1);

        assertEq(firstId, 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.totalMinted(), 1);
        assertEq(nft.nextTokenId(), 2);
        assertEq(nft.remainingSupply(), MAX_SUPPLY - 1);
        assertEq(address(nft).balance, PRICE);
    }

    function test_MintAssignsSequentialTokenIds() public {
        _openSale();
        _mintAs(alice, 3);

        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.ownerOf(2), alice);
        assertEq(nft.ownerOf(3), alice);
        assertEq(nft.totalMinted(), 3);
        assertEq(nft.nextTokenId(), 4);
    }

    function test_MintEmitsNFTMintedEvent() public {
        _openSale();

        vm.expectEmit(true, true, true, true, address(nft));
        emit NFTMinted(alice, 1, PRICE);

        vm.prank(alice);
        nft.mint{value: PRICE}(1);
    }

    function test_MintMultipleInOneTransaction() public {
        _openSale();
        uint256 before = alice.balance;

        _mintAs(alice, 4);

        assertEq(nft.balanceOf(alice), 4);
        assertEq(alice.balance, before - PRICE * 4);
        assertEq(address(nft).balance, PRICE * 4);
    }

    function test_MintFromTwoAccountsKeepsOwnershipSeparate() public {
        _openSale();
        _mintAs(alice, 2);
        _mintAs(bob, 1);

        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.ownerOf(2), alice);
        assertEq(nft.ownerOf(3), bob);
        assertEq(nft.balanceOf(alice), 2);
        assertEq(nft.balanceOf(bob), 1);
    }

    function test_RevertWhen_SaleIsNotActive() public {
        vm.expectRevert(MyNFT.SaleNotActive.selector);
        vm.prank(alice);
        nft.mint{value: PRICE}(1);
    }

    function test_RevertWhen_QuantityIsZero() public {
        _openSale();
        vm.expectRevert(MyNFT.InvalidQuantity.selector);
        vm.prank(alice);
        nft.mint{value: 0}(0);
    }

    function test_RevertWhen_Underpaid() public {
        _openSale();
        vm.expectRevert(abi.encodeWithSelector(MyNFT.InsufficientPayment.selector, PRICE, PRICE - 1));
        vm.prank(alice);
        nft.mint{value: PRICE - 1}(1);
    }

    function test_RevertWhen_NoPaymentSent() public {
        _openSale();
        vm.expectRevert(abi.encodeWithSelector(MyNFT.InsufficientPayment.selector, PRICE, 0));
        vm.prank(alice);
        nft.mint{value: 0}(1);
    }

    function test_RefundsExcessPayment() public {
        _openSale();
        uint256 before = alice.balance;

        vm.prank(alice);
        nft.mint{value: 2 * PRICE}(1);

        assertEq(alice.balance, before - PRICE, "surplus ETH must be refunded");
        assertEq(address(nft).balance, PRICE, "contract keeps only the exact cost");
        assertEq(nft.ownerOf(1), alice);
    }

    /*//////////////////////////////////////////////////////////////
                         3. MAXIMUM SUPPLY TESTS
    //////////////////////////////////////////////////////////////*/

    function test_MintExactMaxSupplySucceeds() public {
        _openSale();
        _mintAs(alice, MAX_SUPPLY);

        assertEq(nft.totalMinted(), MAX_SUPPLY);
        assertEq(nft.remainingSupply(), 0);
        assertEq(nft.nextTokenId(), MAX_SUPPLY + 1);
        assertEq(nft.balanceOf(alice), MAX_SUPPLY);
    }

    function test_RevertWhen_MaxSupplyExceededByOne() public {
        _openSale();
        _mintAs(alice, MAX_SUPPLY);

        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, MAX_SUPPLY, 1));
        vm.prank(alice);
        nft.mint{value: PRICE}(1);
    }

    function test_RevertWhen_QuantityExceedsMaxSupplyInSingleTransaction() public {
        _openSale();

        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, 0, MAX_SUPPLY + 1));
        vm.prank(alice);
        nft.mint{value: PRICE * (MAX_SUPPLY + 1)}(MAX_SUPPLY + 1);
    }

    function test_SupplyCheckRunsBeforePaymentCheck() public {
        _openSale();
        _mintAs(alice, MAX_SUPPLY);

        // Even with zero ETH the supply error wins, because it is checked first.
        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, MAX_SUPPLY, 1));
        vm.prank(alice);
        nft.mint{value: 0}(1);
    }

    /*//////////////////////////////////////////////////////////////
                      4. OWNER MINTING / ACCESS CONTROL
    //////////////////////////////////////////////////////////////*/

    function test_OwnerMintWorksWhileSaleIsClosed() public {
        vm.prank(owner);
        uint256 firstId = nft.ownerMint(bob, 2);

        assertEq(firstId, 1);
        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.ownerOf(2), bob);
        assertEq(nft.totalMinted(), 2);
        assertEq(address(nft).balance, 0, "owner mints are free");
    }

    function test_OwnerMintEmitsZeroPriceEvent() public {
        vm.expectEmit(true, true, true, true, address(nft));
        emit NFTMinted(bob, 1, 0);

        vm.prank(owner);
        nft.ownerMint(bob, 1);
    }

    function test_OwnerMintRespectsMaxSupply() public {
        vm.prank(owner);
        nft.ownerMint(bob, MAX_SUPPLY);

        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, MAX_SUPPLY, 1));
        vm.prank(owner);
        nft.ownerMint(bob, 1);
    }

    function test_RevertWhen_OwnerMintCallerIsNotOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.ownerMint(alice, 1);
    }

    function test_RevertWhen_OwnerMintToZeroAddress() public {
        vm.expectRevert(MyNFT.InvalidRecipient.selector);
        vm.prank(owner);
        nft.ownerMint(address(0), 1);
    }

    function test_RevertWhen_OwnerMintQuantityIsZero() public {
        vm.expectRevert(MyNFT.InvalidQuantity.selector);
        vm.prank(owner);
        nft.ownerMint(bob, 0);
    }

    function test_SetSaleActiveTogglesAndEmits() public {
        vm.expectEmit(false, false, false, true, address(nft));
        emit SaleStatusUpdated(true);
        vm.prank(owner);
        nft.setSaleActive(true);
        assertTrue(nft.saleActive());

        vm.expectEmit(false, false, false, true, address(nft));
        emit SaleStatusUpdated(false);
        vm.prank(owner);
        nft.setSaleActive(false);
        assertFalse(nft.saleActive());
    }

    function test_RevertWhen_NonOwnerSetsSaleActive() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setSaleActive(true);
    }

    /*//////////////////////////////////////////////////////////////
                    5. TOKEN URI / METADATA TESTS
    //////////////////////////////////////////////////////////////*/

    function test_TokenURIUsesBaseURIAndTokenId() public {
        _openSale();
        _mintAs(alice, 2);

        assertEq(nft.tokenURI(1), string.concat(BASE_URI, "1"));
        assertEq(nft.tokenURI(2), string.concat(BASE_URI, "2"));
    }

    function test_TokenURIFollowsBaseURIUpdate() public {
        _openSale();
        _mintAs(alice, 1);

        string memory newBase = "https://cdn.example.com/metadata/";
        vm.prank(owner);
        nft.setBaseURI(newBase);

        assertEq(nft.baseURI(), newBase);
        assertEq(nft.tokenURI(1), string.concat(newBase, "1"));
    }

    function test_SetBaseURIEmitsEvent() public {
        vm.expectEmit(false, false, false, true, address(nft));
        emit BaseURIUpdated("https://new.example.com/");

        vm.prank(owner);
        nft.setBaseURI("https://new.example.com/");
    }

    function test_SetTokenURIOverridesBaseURI() public {
        _openSale();
        _mintAs(alice, 2);

        vm.expectEmit(true, false, false, true, address(nft));
        emit TokenURIUpdated(1, TOKEN_ONE_URI);

        vm.prank(owner);
        nft.setTokenURI(1, TOKEN_ONE_URI);

        assertEq(nft.tokenURI(1), TOKEN_ONE_URI);
        assertEq(nft.tokenURI(2), string.concat(BASE_URI, "2"), "other tokens keep the base URI");
    }

    function test_RevertWhen_SetTokenURIForNonexistentToken() public {
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 42));
        vm.prank(owner);
        nft.setTokenURI(42, TOKEN_ONE_URI);
    }

    function test_RevertWhen_NonOwnerSetsTokenURI() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setTokenURI(1, TOKEN_ONE_URI);
    }

    function test_RevertWhen_NonOwnerSetsBaseURI() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setBaseURI("https://attacker.example.com/");
    }

    function test_RevertWhen_BaseURIIsSetToEmpty() public {
        vm.expectRevert(MyNFT.EmptyBaseURI.selector);
        vm.prank(owner);
        nft.setBaseURI("");
    }

    function test_RevertWhen_TokenURIOfNonexistentToken() public {
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 1));
        nft.tokenURI(1);
    }

    /*//////////////////////////////////////////////////////////////
                        6. OWNERSHIP / TRANSFER TESTS
    //////////////////////////////////////////////////////////////*/

    function test_OwnerOfAndBalanceOf() public {
        _openSale();
        _mintAs(alice, 2);

        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.balanceOf(alice), 2);
        assertEq(nft.balanceOf(bob), 0);
    }

    function test_TransferFromUpdatesOwnership() public {
        _openSale();
        _mintAs(alice, 1);

        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);

        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.balanceOf(alice), 0);
        assertEq(nft.balanceOf(bob), 1);
    }

    function test_SafeTransferToReceiverContract() public {
        GoodReceiver receiver = new GoodReceiver();
        _openSale();
        _mintAs(alice, 1);

        vm.prank(alice);
        nft.safeTransferFrom(alice, address(receiver), 1);

        assertEq(nft.ownerOf(1), address(receiver));
    }

    function test_RevertWhen_SafeTransferToNonReceiverContract() public {
        BadReceiver bad = new BadReceiver();
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(bad)));
        vm.prank(alice);
        nft.safeTransferFrom(alice, address(bad), 1);
    }

    function test_ApprovedOperatorCanTransfer() public {
        _openSale();
        _mintAs(alice, 1);

        vm.prank(alice);
        nft.approve(bob, 1);
        assertEq(nft.getApproved(1), bob);

        vm.prank(bob);
        nft.transferFrom(alice, bob, 1);
        assertEq(nft.ownerOf(1), bob);
    }

    function test_ApprovalForAllAllowsTransfer() public {
        _openSale();
        _mintAs(alice, 2);

        vm.prank(alice);
        nft.setApprovalForAll(bob, true);
        assertTrue(nft.isApprovedForAll(alice, bob));

        vm.prank(bob);
        nft.transferFrom(alice, bob, 1);
        assertEq(nft.ownerOf(1), bob);
    }

    function test_RevertWhen_UnauthorizedTransfer() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, bob, 1));
        vm.prank(bob);
        nft.transferFrom(alice, bob, 1);
    }

    function test_RevertWhen_TransferToZeroAddress() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)));
        vm.prank(alice);
        nft.transferFrom(alice, address(0), 1);
    }

    function test_TransferredTokenKeepsMetadataAndId() public {
        _openSale();
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);

        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.tokenURI(1), string.concat(BASE_URI, "1"));
        assertEq(nft.totalMinted(), 1, "transfers must not mint");
    }

    /*//////////////////////////////////////////////////////////////
                        7. WITHDRAWAL TESTS
    //////////////////////////////////////////////////////////////*/

    function test_WithdrawSendsFullBalanceToOwner() public {
        _openSale();
        _mintAs(alice, 2);
        uint256 expected = PRICE * 2;
        assertEq(address(nft).balance, expected);

        uint256 before = owner.balance;
        vm.prank(owner);
        nft.withdraw();

        assertEq(owner.balance, before + expected);
        assertEq(address(nft).balance, 0);
    }

    function test_WithdrawEmitsEvent() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectEmit(true, false, false, true, address(nft));
        emit Withdrawn(owner, PRICE);

        vm.prank(owner);
        nft.withdraw();
    }

    function test_WithdrawToCustomAddress() public {
        _openSale();
        _mintAs(alice, 3);

        uint256 before = bob.balance;
        vm.prank(owner);
        nft.withdrawTo(payable(bob));

        assertEq(bob.balance, before + PRICE * 3);
        assertEq(address(nft).balance, 0);
    }

    function test_RevertWhen_WithdrawWithNoFunds() public {
        vm.expectRevert(MyNFT.NoFundsToWithdraw.selector);
        vm.prank(owner);
        nft.withdraw();
    }

    function test_RevertWhen_WithdrawByNonOwner() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.withdraw();
    }

    function test_RevertWhen_WithdrawToByNonOwner() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.withdrawTo(payable(alice));
    }

    function test_RevertWhen_WithdrawToZeroAddress() public {
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(MyNFT.InvalidRecipient.selector);
        vm.prank(owner);
        nft.withdrawTo(payable(address(0)));
    }

    function test_RevertWhen_WithdrawToContractThatRejectsEth() public {
        NoReceiveMinter sink = new NoReceiveMinter();
        _openSale();
        _mintAs(alice, 1);

        vm.expectRevert(abi.encodeWithSelector(MyNFT.WithdrawFailed.selector, address(sink), PRICE));
        vm.prank(owner);
        nft.withdrawTo(payable(address(sink)));
    }

    function test_WithdrawCanBeRepeatedForNewSales() public {
        _openSale();
        _mintAs(alice, 1);
        vm.prank(owner);
        nft.withdraw();

        _mintAs(bob, 1);
        uint256 before = owner.balance;
        vm.prank(owner);
        nft.withdraw();

        assertEq(owner.balance, before + PRICE);
        assertEq(address(nft).balance, 0);
    }

    /*//////////////////////////////////////////////////////////////
                   8. EDGE CASES / SECURITY TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SafeMintToContractWithReceiverHook() public {
        GoodReceiver receiver = new GoodReceiver();
        vm.deal(address(receiver), 1 ether);
        _openSale();

        receiver.buy{value: PRICE}(nft, 1);

        assertEq(nft.ownerOf(1), address(receiver));
    }

    function test_RevertWhen_MintingToContractWithoutHook() public {
        BadReceiver bad = new BadReceiver();
        vm.deal(address(bad), 1 ether);
        _openSale();

        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(bad)));
        bad.buy{value: PRICE}(nft, 1);
    }

    function test_ReentrancyIsBlockedDuringMint() public {
        ReentrantMinter attacker = new ReentrantMinter(nft);
        vm.deal(address(attacker), 10 ether);
        _openSale();

        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        attacker.attack{value: PRICE}(1);

        assertEq(nft.totalMinted(), 0, "the whole transaction must revert");
    }

    function test_RevertWhen_RefundCannotBeDelivered() public {
        NoReceiveMinter buyer = new NoReceiveMinter();
        vm.deal(address(buyer), 10 ether);
        _openSale();

        vm.expectRevert(abi.encodeWithSelector(MyNFT.RefundFailed.selector, address(buyer), PRICE));
        buyer.buy{value: 2 * PRICE}(nft, 1);
    }

    function test_FreeMintRefundsEverything() public {
        MyNFT free = new MyNFT(NAME, SYMBOL, 0, 3, BASE_URI, owner);
        vm.prank(owner);
        free.setSaleActive(true);

        uint256 before = alice.balance;
        vm.prank(alice);
        free.mint{value: 1 ether}(1);

        assertEq(alice.balance, before, "free mint returns the whole payment");
        assertEq(address(free).balance, 0);
        assertEq(free.ownerOf(1), alice);
    }

    function test_SoldOutCollectionStillServesMetadata() public {
        _openSale();
        _mintAs(alice, MAX_SUPPLY);

        assertEq(nft.remainingSupply(), 0);
        assertEq(nft.tokenURI(MAX_SUPPLY), string.concat(BASE_URI, vm.toString(MAX_SUPPLY)));

        vm.expectRevert(abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, MAX_SUPPLY, 1));
        vm.prank(bob);
        nft.mint{value: PRICE}(1);
    }

    function test_OwnerCanBeTransferredAndKeepsPrivileges() public {
        _openSale();
        _mintAs(alice, 1);

        vm.prank(owner);
        nft.transferOwnership(bob);
        assertEq(nft.owner(), bob);

        // Old owner lost access, new owner has it.
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, owner));
        vm.prank(owner);
        nft.setSaleActive(false);

        vm.prank(bob);
        nft.withdraw();
        assertEq(address(nft).balance, 0);
    }

    /*//////////////////////////////////////////////////////////////
                           9. FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    /// @dev Any quantity inside the cap must mint exactly that many sequential ids.
    function testFuzz_MintQuantityWithinSupply(uint256 rawQuantity) public {
        uint256 quantity = bound(rawQuantity, 1, MAX_SUPPLY);
        _openSale();

        uint256 firstId = _mintAs(alice, quantity);

        assertEq(firstId, 1);
        assertEq(nft.balanceOf(alice), quantity);
        assertEq(nft.totalMinted(), quantity);
        assertEq(nft.remainingSupply(), MAX_SUPPLY - quantity);
        assertEq(nft.ownerOf(quantity), alice);
    }

    /// @dev Sequential ids: every minted id is owned by the buyer, and no id is skipped.
    function testFuzz_SequentialTokenIds(uint256 rawQuantity) public {
        uint256 quantity = bound(rawQuantity, 1, MAX_SUPPLY);
        _openSale();
        _mintAs(alice, quantity);

        for (uint256 id = 1; id <= quantity; ++id) {
            assertEq(nft.ownerOf(id), alice);
            assertEq(nft.tokenURI(id), string.concat(BASE_URI, vm.toString(id)));
        }
    }

    /// @dev The contract must hold exactly `price * quantity` and refund everything else.
    function testFuzz_MintCostAccounting(uint96 rawPrice, uint8 rawQuantity, uint96 rawOverpay) public {
        uint256 price = bound(uint256(rawPrice), 0, 5 ether);
        uint256 quantity = bound(uint256(rawQuantity), 1, MAX_SUPPLY);
        uint256 overpay = bound(uint256(rawOverpay), 0, 10 ether);

        MyNFT fuzzed = new MyNFT(NAME, SYMBOL, price, MAX_SUPPLY, BASE_URI, owner);
        vm.prank(owner);
        fuzzed.setSaleActive(true);

        uint256 cost = price * quantity;
        uint256 before = alice.balance;

        vm.prank(alice);
        fuzzed.mint{value: cost + overpay}(quantity);

        assertEq(fuzzed.balanceOf(alice), quantity);
        assertEq(address(fuzzed).balance, cost, "contract keeps exactly the cost");
        assertEq(alice.balance, before - cost, "only the cost leaves the buyer");
    }

    /// @dev Withdrawals always move the entire balance to the owner.
    function testFuzz_WithdrawEmptiesContract(uint96 rawPrice, uint8 rawQuantity) public {
        // A zero price would collect no ETH, and `withdraw` correctly reverts with
        // `NoFundsToWithdraw` (covered by test_RevertWhen_WithdrawWithNoFunds).
        uint256 price = bound(uint256(rawPrice), 1, 2 ether);
        uint256 quantity = bound(uint256(rawQuantity), 1, MAX_SUPPLY);

        MyNFT fuzzed = new MyNFT(NAME, SYMBOL, price, MAX_SUPPLY, BASE_URI, owner);
        vm.prank(owner);
        fuzzed.setSaleActive(true);

        vm.prank(alice);
        fuzzed.mint{value: price * quantity}(quantity);

        uint256 collected = address(fuzzed).balance;
        uint256 before = owner.balance;

        vm.prank(owner);
        fuzzed.withdraw();

        assertEq(owner.balance, before + collected);
        assertEq(address(fuzzed).balance, 0);
    }

    /// @dev Any non-zero address can become the owner of a transferred token.
    function testFuzz_TransferOwnershipOfToken(address newOwner) public {
        vm.assume(newOwner != address(0));
        vm.assume(newOwner != alice);
        vm.assume(newOwner != address(nft));

        _openSale();
        _mintAs(alice, 1);

        vm.prank(alice);
        nft.transferFrom(alice, newOwner, 1);

        assertEq(nft.ownerOf(1), newOwner);
        assertEq(nft.balanceOf(newOwner), 1);
        assertEq(nft.balanceOf(alice), 0);
    }

    /// @dev Owner mint never charges ETH, regardless of the configured price.
    function testFuzz_OwnerMintIsFree(uint96 rawPrice, uint8 rawQuantity) public {
        uint256 price = bound(uint256(rawPrice), 0, 10 ether);
        uint256 quantity = bound(uint256(rawQuantity), 1, MAX_SUPPLY);

        MyNFT fuzzed = new MyNFT(NAME, SYMBOL, price, MAX_SUPPLY, BASE_URI, owner);
        uint256 before = owner.balance;

        vm.prank(owner);
        fuzzed.ownerMint(bob, quantity);

        assertEq(fuzzed.balanceOf(bob), quantity);
        assertEq(owner.balance, before);
        assertEq(address(fuzzed).balance, 0);
    }

    /// @dev The supply cap can never be exceeded through any sequence of paid + owner mints.
    function testFuzz_SupplyCapNeverExceeded(uint8 rawFirst, uint8 rawSecond) public {
        uint256 first = bound(uint256(rawFirst), 1, MAX_SUPPLY);
        uint256 second = bound(uint256(rawSecond), 1, MAX_SUPPLY);
        _openSale();

        _mintAs(alice, first);

        if (first + second > MAX_SUPPLY) {
            vm.expectRevert(
                abi.encodeWithSelector(MyNFT.MaxSupplyExceeded.selector, MAX_SUPPLY, first, second)
            );
            vm.prank(bob);
            nft.mint{value: PRICE * second}(second);
        } else {
            _mintAs(bob, second);
        }

        assertLe(nft.totalMinted(), MAX_SUPPLY);
    }
}
