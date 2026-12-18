// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PropertyNFT} from "../../src/property/PropertyNFT.sol";

/// @dev This test contract plays the "factory" role directly.
contract PropertyNFTTest is Test {
    PropertyNFT internal nft;

    address internal owner = makeAddr("owner");
    address internal appraiser = makeAddr("appraiser");
    address internal issuer = makeAddr("issuer");
    address internal alice = makeAddr("alice");
    address internal shares = makeAddr("shares");

    bytes32 internal constant DOC = keccak256("deed");
    bytes32 internal constant REPORT = keccak256("report-1");

    function setUp() public {
        vm.warp(10_000);
        nft = new PropertyNFT(owner);
        vm.startPrank(owner);
        nft.setFactory(address(this));
        nft.setAppraiser(appraiser);
        vm.stopPrank();
    }

    function _mint() internal returns (uint256) {
        return nft.mintProperty(issuer, DOC, "ipfs://p1", 500_000e6, REPORT);
    }

    /*//////////////////////////// minting ////////////////////////////*/

    function test_mint_storesRecordAndInitialValuation() public {
        uint256 id = _mint();
        assertEq(id, 1);
        assertEq(nft.ownerOf(id), issuer);
        assertEq(nft.tokenURI(id), "ipfs://p1");

        PropertyNFT.PropertyInfo memory info = nft.getProperty(id);
        assertEq(info.documentHash, DOC);
        assertEq(info.metadataURI, "ipfs://p1");
        assertEq(uint8(info.status), uint8(PropertyNFT.PropertyStatus.Draft));
        assertEq(info.sharesToken, address(0));
        assertEq(info.createdAt, 10_000);

        assertEq(nft.valuationCount(id), 1);
        PropertyNFT.Valuation memory v = nft.latestValuation(id);
        assertEq(v.amount, 500_000e6);
        assertEq(v.date, 10_000);
        assertEq(v.reportHash, REPORT);
    }

    function test_mint_idsStartAtOneAndIncrease() public {
        assertEq(_mint(), 1);
        assertEq(_mint(), 2);
        assertEq(nft.nextTokenId(), 3);
    }

    function test_mint_onlyFactory() public {
        vm.expectRevert(PropertyNFT.NotFactory.selector);
        vm.prank(alice);
        nft.mintProperty(issuer, DOC, "x", 1, REPORT);
    }

    function test_mint_rejectsZeroRecipientAndZeroValuation() public {
        vm.expectRevert(PropertyNFT.ZeroAddress.selector);
        nft.mintProperty(address(0), DOC, "x", 1, REPORT);
        vm.expectRevert(PropertyNFT.ZeroValuation.selector);
        nft.mintProperty(issuer, DOC, "x", 0, REPORT);
    }

    /*//////////////////////////// roles ////////////////////////////*/

    function test_roleSettersOnlyOwnerAndRejectZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setFactory(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setAppraiser(alice);

        vm.startPrank(owner);
        vm.expectRevert(PropertyNFT.ZeroAddress.selector);
        nft.setFactory(address(0));
        vm.expectRevert(PropertyNFT.ZeroAddress.selector);
        nft.setAppraiser(address(0));
        vm.stopPrank();
    }

    /*//////////////////////////// valuations ////////////////////////////*/

    function test_valuationHistoryKeepsOrder() public {
        uint256 id = _mint();

        vm.warp(20_000);
        vm.prank(appraiser);
        nft.addValuation(id, 520_000e6, keccak256("r2"));
        vm.warp(30_000);
        vm.prank(appraiser);
        nft.addValuation(id, 540_000e6, keccak256("r3"));

        assertEq(nft.valuationCount(id), 3);
        assertEq(nft.valuationAt(id, 0).amount, 500_000e6);
        assertEq(nft.valuationAt(id, 1).amount, 520_000e6);
        assertEq(nft.valuationAt(id, 2).amount, 540_000e6);
        assertEq(nft.valuationAt(id, 2).date, 30_000);
        assertEq(nft.latestValuation(id).amount, 540_000e6);
    }

    function test_addValuation_onlyAppraiser() public {
        uint256 id = _mint();
        vm.expectRevert(PropertyNFT.NotAppraiser.selector);
        vm.prank(alice);
        nft.addValuation(id, 1, REPORT);
        vm.expectRevert(PropertyNFT.NotAppraiser.selector);
        nft.addValuation(id, 1, REPORT); // the factory is not the appraiser either
    }

    function test_addValuation_zeroAmountAndUnknownProperty() public {
        uint256 id = _mint();
        vm.expectRevert(PropertyNFT.ZeroValuation.selector);
        vm.prank(appraiser);
        nft.addValuation(id, 0, REPORT);
        vm.expectRevert(PropertyNFT.PropertyNotFound.selector);
        vm.prank(appraiser);
        nft.addValuation(99, 1, REPORT);
    }

    /*//////////////////////////// shares link ////////////////////////////*/

    function test_setSharesToken_linksOnceAndListsProperty() public {
        uint256 id = _mint();
        nft.setSharesToken(id, shares);
        PropertyNFT.PropertyInfo memory info = nft.getProperty(id);
        assertEq(info.sharesToken, shares);
        assertEq(uint8(info.status), uint8(PropertyNFT.PropertyStatus.Listed));

        vm.expectRevert(PropertyNFT.SharesTokenAlreadySet.selector);
        nft.setSharesToken(id, makeAddr("other"));
    }

    function test_setSharesToken_onlyFactoryAndNoZero() public {
        uint256 id = _mint();
        vm.expectRevert(PropertyNFT.NotFactory.selector);
        vm.prank(alice);
        nft.setSharesToken(id, shares);
        vm.expectRevert(PropertyNFT.ZeroAddress.selector);
        nft.setSharesToken(id, address(0));
    }

    function test_setStatus_ownerCanDelist() public {
        uint256 id = _mint();
        vm.prank(owner);
        nft.setStatus(id, PropertyNFT.PropertyStatus.Delisted);
        assertEq(uint8(nft.getProperty(id).status), uint8(PropertyNFT.PropertyStatus.Delisted));

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        nft.setStatus(id, PropertyNFT.PropertyStatus.Listed);
    }

    /*//////////////////////////// locked transfers ////////////////////////////*/

    function test_transfersAreLocked() public {
        uint256 id = _mint();

        vm.expectRevert(PropertyNFT.TransfersLocked.selector);
        vm.prank(issuer);
        nft.transferFrom(issuer, alice, id);

        vm.expectRevert(PropertyNFT.TransfersLocked.selector);
        vm.prank(issuer);
        nft.safeTransferFrom(issuer, alice, id);

        assertEq(nft.ownerOf(id), issuer);
    }

    function test_approvedOperatorCannotTransferEither() public {
        uint256 id = _mint();
        vm.prank(issuer);
        nft.approve(alice, id);
        vm.expectRevert(PropertyNFT.TransfersLocked.selector);
        vm.prank(alice);
        nft.transferFrom(issuer, alice, id);
    }

    /*//////////////////////////// views ////////////////////////////*/

    function test_unknownPropertyReverts() public {
        vm.expectRevert(PropertyNFT.PropertyNotFound.selector);
        nft.getProperty(1);
        vm.expectRevert(PropertyNFT.PropertyNotFound.selector);
        nft.getProperty(0);
        vm.expectRevert(PropertyNFT.PropertyNotFound.selector);
        nft.latestValuation(1);
        vm.expectRevert(PropertyNFT.PropertyNotFound.selector);
        nft.valuationCount(1);
    }
}
