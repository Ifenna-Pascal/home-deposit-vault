// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SavingsVault} from "../src/SavingsVault.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {MockUSDC} from "../test/mocks/MockUSDC.sol";

/// @notice TESTNET / LOCAL ONLY. Deploys MockUSDC, the vault, allows the token and creates one program.
///
/// Local:   anvil                       (in another terminal)
///          forge script script/DeploySavingsVault.s.sol --rpc-url http://127.0.0.1:8545 \
///              --account <name> --broadcast
/// Testnet: use `--account <name>` (made with `cast wallet import`). NEVER pass a raw private key.
///
/// Optional env overrides: ENROLL_DAYS (default 7), START_DAYS (default 7), FEE_BPS (default 500).
contract DeploySavingsVault is Script {
    function run() external returns (SavingsVault vault, MockUSDC usdc, uint256 programId) {
        uint256 enrollDays = vm.envOr("ENROLL_DAYS", uint256(7));
        uint256 startDays = vm.envOr("START_DAYS", uint256(7));
        uint256 feeBps = vm.envOr("FEE_BPS", uint256(500));

        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();

        usdc = new MockUSDC(); // testnet only: never deploy the mock to a real network
        vault = new SavingsVault(deployer);
        vault.setTokenAllowed(address(usdc), true);

        programId = vault.createProgram(
            ISavingsVault.CreateProgramParams({
                token: IERC20(address(usdc)),
                name: "12-month Home Deposit",
                enrollmentEnd: uint64(block.timestamp + enrollDays * 1 days),
                startTime: uint64(block.timestamp + startDays * 1 days),
                installmentCount: 12,
                installmentInterval: 30 days,
                graceSeconds: 3 days,
                earlyExitFeeBps: uint16(feeBps),
                minTarget: 100e6,
                maxTarget: 10_000e6
            })
        );
        vm.stopBroadcast();

        console.log("MockUSDC     :", address(usdc));
        console.log("SavingsVault :", address(vault));
        console.log("Program id   :", programId);
        console.log("Owner        :", deployer);
    }
}
