// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockUSDC} from "../test/mocks/MockUSDC.sol";
import {ComplianceRegistry} from "../src/compliance/ComplianceRegistry.sol";
import {PropertyNFT} from "../src/property/PropertyNFT.sol";
import {PropertyShares} from "../src/property/PropertyShares.sol";
import {ShareSale} from "../src/property/ShareSale.sol";
import {PropertyFactory} from "../src/property/PropertyFactory.sol";

/// @notice LOCAL DEMO ONLY (anvil). The deployer plays every role: admin, verifier, issuer, manager, buyer.
///   anvil
///   forge script script/DeployProperty.s.sol --rpc-url http://127.0.0.1:8545 --account <name> --broadcast
/// Runs: list a property -> buy -> close offering -> deposit rent -> claim.
contract DeployProperty is Script {
    function run() external {
        vm.startBroadcast();
        (, address me,) = vm.readCallers();

        MockUSDC usdc = new MockUSDC();
        ComplianceRegistry registry = new ComplianceRegistry(me);
        PropertyNFT nft = new PropertyNFT(me);
        ShareSale sale = new ShareSale(me, registry);
        PropertyFactory factory = new PropertyFactory(me, nft, sale, registry);

        registry.setVerifier(me);
        nft.setFactory(address(factory));
        nft.setAppraiser(me);
        sale.setFactory(address(factory));
        factory.setIssuer(me, true);
        registry.setApproved(me, uint64(block.timestamp + 365 days));
        usdc.mint(me, 1_000_000e6);

        (uint256 id, address sharesAddr) = factory.createProperty(
            PropertyFactory.CreatePropertyParams({
                metadataURI: "ipfs://demo-property",
                documentHash: keccak256("demo-deed"),
                valuationAmount: 100_000e6,
                valuationReportHash: keccak256("demo-valuation"),
                shareName: "Demo Property",
                shareSymbol: "DEMO",
                totalShares: 1_000,
                pricePerShare: 100e6,
                paymentToken: IERC20(address(usdc)),
                treasury: me,
                manager: me,
                saleStart: uint64(block.timestamp),
                saleEnd: uint64(block.timestamp + 30 days),
                minPurchase: 1,
                maxPerWallet: 0
            })
        );
        PropertyShares shares = PropertyShares(sharesAddr);

        usdc.approve(address(sale), type(uint256).max);
        sale.buy(id, 400, type(uint256).max);
        sale.closeOffering(id);

        usdc.approve(sharesAddr, 1_000e6);
        shares.depositRent(1_000e6, 100e6, keccak256("month-1"));
        uint256 claimed = shares.claimRent();
        vm.stopBroadcast();

        console.log("Registry :", address(registry));
        console.log("NFT      :", address(nft));
        console.log("Sale     :", address(sale));
        console.log("Factory  :", address(factory));
        console.log("Shares   :", sharesAddr);
        console.log("Rent claimed (units):", claimed);
    }
}
