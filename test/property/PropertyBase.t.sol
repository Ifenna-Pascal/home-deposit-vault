// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockUSDC} from "../mocks/MockUSDC.sol";
import {ComplianceRegistry} from "../../src/compliance/ComplianceRegistry.sol";
import {PropertyNFT} from "../../src/property/PropertyNFT.sol";
import {PropertyShares} from "../../src/property/PropertyShares.sol";
import {ShareSale} from "../../src/property/ShareSale.sol";
import {PropertyFactory} from "../../src/property/PropertyFactory.sol";

/// @notice Shared setup for the Stage 2 (property) tests. Abstract: test files inherit from it.
abstract contract PropertyBase is Test {
    uint256 internal constant USDC = 1e6;
    uint256 internal constant TOTAL_SHARES = 1_000;
    uint256 internal constant PRICE = 100 * USDC; // per whole share

    MockUSDC internal usdc;
    ComplianceRegistry internal registry;
    PropertyNFT internal nft;
    ShareSale internal sale;
    PropertyFactory internal factory;

    address internal admin = makeAddr("admin");
    address internal verifier = makeAddr("verifier");
    address internal appraiser = makeAddr("appraiser");
    address internal issuer = makeAddr("issuer");
    address internal treasury = makeAddr("treasury");
    address internal manager = makeAddr("manager");
    address internal bob = makeAddr("bob"); // approved buyer
    address internal carol = makeAddr("carol"); // approved buyer
    address internal dave = makeAddr("dave"); // approved buyer
    address internal outsider = makeAddr("outsider"); // NOT approved

    uint64 internal approvalEnd;

    function setUp() public virtual {
        usdc = new MockUSDC();

        vm.startPrank(admin);
        registry = new ComplianceRegistry(admin);
        registry.setVerifier(verifier);
        nft = new PropertyNFT(admin);
        sale = new ShareSale(admin, registry);
        factory = new PropertyFactory(admin, nft, sale, registry);
        nft.setFactory(address(factory));
        nft.setAppraiser(appraiser);
        sale.setFactory(address(factory));
        factory.setIssuer(issuer, true);
        vm.stopPrank();

        approvalEnd = uint64(block.timestamp + 365 days);
        vm.startPrank(verifier);
        registry.setApproved(bob, approvalEnd);
        registry.setApproved(carol, approvalEnd);
        registry.setApproved(dave, approvalEnd);
        vm.stopPrank();

        address[4] memory payers = [bob, carol, dave, outsider];
        for (uint256 i = 0; i < payers.length; i++) {
            usdc.mint(payers[i], 1_000_000 * USDC);
            vm.prank(payers[i]);
            usdc.approve(address(sale), type(uint256).max);
        }
        usdc.mint(manager, 10_000_000 * USDC);
    }

    /// @dev A valid parameter set. 1,000 shares at 100 USDC, sale open for 30 days.
    function _params() internal view returns (PropertyFactory.CreatePropertyParams memory p) {
        p = PropertyFactory.CreatePropertyParams({
            metadataURI: "ipfs://property-1",
            documentHash: keccak256("title-deed"),
            valuationAmount: 100_000 * USDC,
            valuationReportHash: keccak256("valuation-1"),
            shareName: "Lekki Apartment 1",
            shareSymbol: "LEK1",
            totalShares: TOTAL_SHARES,
            pricePerShare: PRICE,
            paymentToken: IERC20(address(usdc)),
            treasury: treasury,
            manager: manager,
            saleStart: uint64(block.timestamp),
            saleEnd: uint64(block.timestamp + 30 days),
            minPurchase: 1,
            maxPerWallet: 0
        });
    }

    function _createProperty() internal returns (uint256 tokenId, PropertyShares shares) {
        vm.prank(issuer);
        (uint256 id, address s) = factory.createProperty(_params());
        return (id, PropertyShares(s));
    }

    function _createProperty(PropertyFactory.CreatePropertyParams memory p)
        internal
        returns (uint256 tokenId, PropertyShares shares)
    {
        vm.prank(issuer);
        (uint256 id, address s) = factory.createProperty(p);
        return (id, PropertyShares(s));
    }

    function _buy(address who, uint256 tokenId, uint256 n) internal {
        vm.prank(who);
        sale.buy(tokenId, n, type(uint256).max);
    }

    function _close(uint256 tokenId) internal {
        vm.prank(issuer);
        sale.closeOffering(tokenId);
    }

    function _depositRent(PropertyShares shares, uint256 gross, uint256 expenses) internal {
        vm.startPrank(manager);
        usdc.approve(address(shares), gross);
        shares.depositRent(gross, expenses, bytes32("memo"));
        vm.stopPrank();
    }

    function _claim(address who, PropertyShares shares) internal returns (uint256 amount) {
        vm.prank(who);
        amount = shares.claimRent();
    }

    /// @dev bob 600 + carol 400 = sold out, then closed. A convenient "live" property.
    function _soldOutProperty() internal returns (uint256 tokenId, PropertyShares shares) {
        (tokenId, shares) = _createProperty();
        _buy(bob, tokenId, 600);
        _buy(carol, tokenId, 400);
        _close(tokenId);
    }
}
