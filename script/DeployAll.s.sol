// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockUSDC} from "../test/mocks/MockUSDC.sol";
import {SavingsVault} from "../src/SavingsVault.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {ComplianceRegistry} from "../src/compliance/ComplianceRegistry.sol";
import {PropertyNFT} from "../src/property/PropertyNFT.sol";
import {ShareSale} from "../src/property/ShareSale.sol";
import {PropertyFactory} from "../src/property/PropertyFactory.sol";

/// @notice Deploys and wires EVERYTHING (vault + property contracts), creates one program, and writes
///         deployments/<NETWORK_NAME>.json for the indexer and the web app.
///
/// TESTNET ONLY. Run it through scripts/deploy.sh (it loads .env and uses a keystore account).
///
/// Environment (all optional; defaults to the deployer wallet for every role):
///   NETWORK_NAME         file name under deployments/   (default "base-sepolia")
///   OWNER                final owner of every contract  (default deployer). If different, ownership is
///                        NOMINATED (Ownable2Step): that address must call acceptOwnership() on each contract.
///   VERIFIER, APPRAISER, ISSUER, MANAGER, TREASURY       role wallets
///   USDC_ADDRESS         existing 6-decimal ERC-20; if empty a MockUSDC is deployed
///   ENROLL_DAYS (7), START_DAYS (7), INSTALLMENT_COUNT (12), INSTALLMENT_DAYS (30), GRACE_DAYS (3), FEE_BPS (500)
///   WRITE_DEPLOYMENT     "false" for a dry run that must not touch deployments/*.json
contract DeployAll is Script {
    struct Roles {
        address owner;
        address verifier;
        address appraiser;
        address issuer;
        address manager;
        address treasury;
    }

    struct Deployed {
        address usdc;
        ComplianceRegistry registry;
        PropertyNFT nft;
        ShareSale sale;
        PropertyFactory factory;
        SavingsVault vault;
        uint256 programId;
        uint256 startBlock;
        address deployer;
    }

    function run() external returns (Deployed memory d) {
        string memory network = vm.envOr("NETWORK_NAME", string("base-sepolia"));
        d.startBlock = block.number;

        vm.startBroadcast();
        (, d.deployer,) = vm.readCallers();

        Roles memory r = _roles(d.deployer);
        _deploy(d, r);
        _wire(d, r);
        d.programId = _createProgram(d);
        _handOver(d, r);
        vm.stopBroadcast();

        if (vm.envOr("WRITE_DEPLOYMENT", true)) _writeJson(network, d);
        _log(d);
    }

    function _roles(address deployer) internal view returns (Roles memory r) {
        r.owner = vm.envOr("OWNER", deployer);
        r.verifier = vm.envOr("VERIFIER", deployer);
        r.appraiser = vm.envOr("APPRAISER", deployer);
        r.issuer = vm.envOr("ISSUER", deployer);
        r.manager = vm.envOr("MANAGER", deployer);
        r.treasury = vm.envOr("TREASURY", deployer);
    }

    function _deploy(Deployed memory d, Roles memory r) internal {
        address existing = vm.envOr("USDC_ADDRESS", address(0));
        d.usdc = existing != address(0) ? existing : address(new MockUSDC());

        // The deployer owns everything during wiring; ownership is handed over at the end.
        d.registry = new ComplianceRegistry(d.deployer);
        d.nft = new PropertyNFT(d.deployer);
        d.sale = new ShareSale(d.deployer, d.registry);
        d.factory = new PropertyFactory(d.deployer, d.nft, d.sale, d.registry);
        d.vault = new SavingsVault(d.deployer);
        r; // roles are applied in _wire
    }

    function _wire(Deployed memory d, Roles memory r) internal {
        d.registry.setVerifier(r.verifier);
        d.nft.setFactory(address(d.factory));
        d.nft.setAppraiser(r.appraiser);
        d.sale.setFactory(address(d.factory));
        d.factory.setIssuer(r.issuer, true);

        d.vault.setTokenAllowed(d.usdc, true);
        d.vault.setApprovedSale(address(d.sale), true); // the vault's one trust point
        d.sale.setApprovedVault(address(d.vault), true);
    }

    function _createProgram(Deployed memory d) internal returns (uint256) {
        uint256 enroll = vm.envOr("ENROLL_DAYS", uint256(7));
        uint256 start = vm.envOr("START_DAYS", uint256(7));
        return d.vault.createProgram(
            ISavingsVault.CreateProgramParams({
                token: IERC20(d.usdc),
                name: vm.envOr("PROGRAM_NAME", string("Home Deposit")),
                enrollmentEnd: uint64(block.timestamp + enroll * 1 days),
                startTime: uint64(block.timestamp + start * 1 days),
                installmentCount: uint16(vm.envOr("INSTALLMENT_COUNT", uint256(12))),
                installmentInterval: uint32(vm.envOr("INSTALLMENT_DAYS", uint256(30)) * 1 days),
                graceSeconds: uint32(vm.envOr("GRACE_DAYS", uint256(3)) * 1 days),
                earlyExitFeeBps: uint16(vm.envOr("FEE_BPS", uint256(500))),
                minTarget: 100e6,
                maxTarget: 10_000e6
            })
        );
    }

    /// @dev Ownable2Step: this only NOMINATES the new owner. They must call acceptOwnership().
    function _handOver(Deployed memory d, Roles memory r) internal {
        if (r.owner == d.deployer) return;
        d.registry.transferOwnership(r.owner);
        d.nft.transferOwnership(r.owner);
        d.sale.transferOwnership(r.owner);
        d.factory.transferOwnership(r.owner);
        d.vault.transferOwnership(r.owner);
    }

    function _writeJson(string memory network, Deployed memory d) internal {
        string memory json = string.concat(
            '{\n  "deployed": true,\n  "name": "',
            network,
            '",\n  "chainId": ',
            vm.toString(block.chainid),
            ',\n  "startBlock": ',
            vm.toString(d.startBlock),
            ',\n  "deployer": "',
            vm.toString(d.deployer),
            '",\n  "contracts": {\n    "usdc": "',
            vm.toString(d.usdc),
            '",\n    "registry": "',
            vm.toString(address(d.registry)),
            '",\n    "nft": "',
            vm.toString(address(d.nft)),
            '",\n    "sale": "',
            vm.toString(address(d.sale)),
            '",\n    "factory": "',
            vm.toString(address(d.factory)),
            '",\n    "vault": "',
            vm.toString(address(d.vault)),
            '"\n  },\n  "defaultProgramId": ',
            vm.toString(d.programId),
            "\n}\n"
        );
        vm.writeFile(string.concat("deployments/", network, ".json"), json);
    }

    function _log(Deployed memory d) internal pure {
        console.log("USDC         :", d.usdc);
        console.log("Registry     :", address(d.registry));
        console.log("PropertyNFT  :", address(d.nft));
        console.log("ShareSale    :", address(d.sale));
        console.log("Factory      :", address(d.factory));
        console.log("SavingsVault :", address(d.vault));
        console.log("Program id   :", d.programId);
        console.log("Start block  :", d.startBlock);
    }
}
