// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import "../contracts/PrizeEscrow.sol";
import "../contracts/GameRegistry.sol";
import "../contracts/TimbPrize.sol";
import "../contracts/VRFEntropy.sol";
import "../contracts/TimbYieldVault.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IGameClock} from "../contracts/GameClock.sol";
import {MockTIMBS, MockPrizeVRF} from "./PrizeWindows.t.sol";

/**
 * Game clock gate: a stalled game must not keep paying emissions.
 *
 * Every emission contract (staking, LP farm, boost farm, boost rewarder,
 * yield vault) measured time with block.timestamp, so rewards kept accruing
 * while the game sat stuck between segments. The gate adds an ActivityClock
 * that:
 *   - runs with real time while a segment is live;
 *   - freezes 59:59 after the current segment started if no new segment
 *     has started;
 *   - resumes from the second it froze when TimbPrize starts the next segment
 *     (TimbPrize signals it; a broken clock can never block settlement).
 *
 * Emission contracts read time from the clock (freeze and extend): a stall
 * pushes the end of an emission window back instead of losing the budget.
 * With no clock set they fall back to real time. Swap fees and pot inflows
 * from activity are not gated.
 *
 * The tests reach the setters by name (deployCode / low-level calls); they
 * were committed before the gate and failed until it landed.
 *
 * Audit branch: the staking, LP farm, boost farm and boost rewarder tests are
 * left out here because those contracts are not in this branch (separate quote).
 * The full file is in the main repository.
 *
 * Run: forge test --match-path tests/GameClockGate.t.sol -vvv
 */

interface IActivityClock is IGameClock {
    function onSegmentStart() external;
    function LIVE_SPAN() external view returns (uint256);
}

/// @dev Test-controlled clock for the emission contracts.
contract MockGameClock is IGameClock {
    uint256 public t;
    constructor(uint256 t0) { t = t0; }
    function set(uint256 t1) external { require(t1 >= t, "clock never goes back"); t = t1; }
    function gameTime() external view returns (uint256) { return t; }
}

/// @dev A clock that always reverts: settlement must survive it.
contract RevertingClock {
    function gameTime() external pure returns (uint256) { revert("broken clock"); }
    function onSegmentStart() external pure { revert("broken clock"); }
}

contract GateToken is ERC20 {
    constructor(string memory n) ERC20(n, n) {}
    function mint(address to, uint256 a) external { _mint(to, a); }
}

abstract contract GateHelpers is Test {
    /// @dev Calls setActivityClock(clock) on `target`; fails the test if the
    ///      setter is missing or refuses.
    function _wire(address target, address clock) internal {
        (bool ok, bytes memory ret) =
            target.call(abi.encodeWithSignature("setActivityClock(address)", clock));
        if (!ok) {
            emit log_named_address("setActivityClock failed on", target);
            if (ret.length > 0) assembly { revert(add(ret, 32), mload(ret)) }
            revert("setActivityClock(address) missing");
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// Part A: the ActivityClock against the real game
// ═══════════════════════════════════════════════════════════════════════════

contract ActivityClockTest is GateHelpers {
    TimbPrize    prize;
    MockPrizeVRF coord;
    VRFEntropy   entropy;
    GameRegistry registry;
    IActivityClock clock;

    uint256 constant LIVE = 59 minutes + 59 seconds;

    function setUp() public {
        MockTIMBS timbs = new MockTIMBS();
        PrizeEscrow escrow = new PrizeEscrow();
        registry = new GameRegistry(address(timbs), address(0xBEEF), address(0), 2e18, 1e18);
        prize    = new TimbPrize(address(escrow), address(registry), address(this));
        coord    = new MockPrizeVRF();
        entropy  = new VRFEntropy(address(coord), bytes32(uint256(0xABC)), 42, 3, 200_000, hex"1234");
        entropy.setBoard(address(prize));
        prize.setEntropy(address(entropy));
        registry.setTimbPrize(address(prize));
        escrow.setTimbPrize(address(prize));
        vm.warp(1_000_000);
        prize.startGame();

        clock = IActivityClock(deployCode("ActivityClock.sol:ActivityClock", abi.encode(address(prize))));
        _wire(address(prize), address(clock));
    }

    /// @dev Arm at `armAt`, fulfil, lock at `lockAt` (absolute warps: via-ir
    ///      caches block.timestamp across vm.warp).
    function _settleAt(uint256 armAt, uint256 lockAt) internal {
        uint256 round = prize.currentRound();
        uint256 seg   = prize.currentSegment();
        vm.warp(armAt);
        prize.settleSegment();
        (uint256 reqId, , , ) = entropy.draws(prize.saltFor(round, seg));
        coord.fulfil(address(entropy), reqId, uint256(keccak256(abi.encode(round, seg))));
        vm.warp(lockAt);
        prize.settleSegment();
        if (prize.currentRound() > round) registry.onRoundSettled(round, 0);
    }

    function _armTime(uint256 start) internal view returns (uint256) {
        return start + prize.INTERACTION_WINDOW() + 1;
    }

    function test_Gate_LiveSpanIs5959() public view {
        assertEq(clock.LIVE_SPAN(), LIVE, "freeze 59:59 after a segment starts");
    }

    function test_Gate_ClockRunsDuringSegment() public {
        uint256 start = prize.segmentStartTime();
        uint256 g0 = clock.gameTime();
        vm.warp(start + 30 minutes);
        assertEq(clock.gameTime(), g0 + 30 minutes, "runs with real time while live");
    }

    function test_Gate_ClockFreezesAt5959WithoutNewSegment() public {
        uint256 start = prize.segmentStartTime();
        uint256 g0 = clock.gameTime();
        vm.warp(start + LIVE);
        uint256 frozen = clock.gameTime();
        assertEq(frozen, g0 + LIVE, "reaches 59:59");
        vm.warp(start + 10 hours);
        assertEq(clock.gameTime(), frozen, "stuck game: clock frozen");
        vm.warp(start + 9 days);
        assertEq(clock.gameTime(), frozen, "still frozen days later");
    }

    function test_Gate_ClockResumesWhereItFroze_LateLock() public {
        uint256 start  = prize.segmentStartTime();
        uint256 g0     = clock.gameTime();
        uint256 lockAt = start + prize.SEGMENT_DURATION() + 52 minutes; // slow VRF
        _settleAt(_armTime(start), lockAt);
        assertEq(prize.segmentStartTime(), lockAt, "late lock starts the segment at lock time");
        assertEq(clock.gameTime(), g0 + LIVE, "resumes from the frozen second, no jump");
        vm.warp(lockAt + 10 minutes);
        assertEq(clock.gameTime(), g0 + LIVE + 10 minutes, "then runs again");
    }

    function test_Gate_ClockResumes_DeepStall() public {
        uint256 start  = prize.segmentStartTime();
        uint256 g0     = clock.gameTime();
        uint256 lockAt = start + 3 days;
        _settleAt(_armTime(start), lockAt);
        assertEq(clock.gameTime(), g0 + LIVE, "3-day stall adds nothing");
        vm.warp(lockAt + LIVE);
        assertEq(clock.gameTime(), g0 + 2 * LIVE, "second segment runs its full span");
    }

    function test_Gate_HealthyGame_LosesOnlyTheSettleGap() public {
        // via-ir caches block.timestamp across vm.warp: track wall time by hand.
        uint256 wall0 = prize.segmentStartTime();
        uint256 wallNow;
        uint256 g0    = clock.gameTime();
        uint256 last  = g0;
        // A full round on time: each lock 1 s past the 60:00 mark.
        for (uint256 i = 0; i < 6; i++) {
            uint256 s = prize.segmentStartTime();
            wallNow = s + prize.SEGMENT_DURATION() + 1;
            _settleAt(_armTime(s), wallNow);
            uint256 g = clock.gameTime();
            assertGe(g, last, "never goes backwards");
            last = g;
        }
        assertEq(prize.currentRound(), 2);
        uint256 wallSpent = wallNow - wall0;
        uint256 gameSpent = clock.gameTime() - g0;
        // Frozen from 59:59 until each lock at 60:01: 2 s per segment.
        assertEq(wallSpent - gameSpent, 6 * 2, "healthy game loses only the settle gap");
    }

    function test_Gate_OnlyPrizeCanSignal() public {
        vm.prank(address(0xBAD));
        vm.expectRevert();
        clock.onSegmentStart();
    }

    function test_Gate_BrokenClockNeverBlocksSettlement() public {
        RevertingClock bad = new RevertingClock();
        _wire(address(prize), address(bad));
        uint256 start = prize.segmentStartTime();
        _settleAt(_armTime(start), start + prize.SEGMENT_DURATION() + 1);
        assertEq(prize.currentSegment(), 2, "settled despite a reverting clock");
    }
}

// ─── Yield vault ────────────────────────────────────────────────────────────

contract YieldVaultGateTest is GateHelpers {
    TimbYieldVault vault;
    MockGameClock clock;
    address registry = address(0xA1);
    uint256 wall0;

    receive() external payable {}

    function setUp() public {
        vm.warp(10_000_000);
        wall0 = 10_000_000;
        vault = new TimbYieldVault();
        vault.setGameRegistry(registry);
        vault.setTimbPrize(address(this));
        vault.setYieldAPRBps(1000);
        vault.fund{value: 5 ether}();
        clock = new MockGameClock(wall0);
        _wire(address(vault), address(clock));
        vm.prank(registry);
        vault.register(1, address(0), 1 ether);
    }

    function test_Gate_YieldVault_NoAccrualWhileFrozen() public {
        clock.set(wall0 + 10 days); vm.warp(wall0 + 10 days);
        uint256 a = vault.previewAccrued();
        assertGt(a, 0, "accrues while the game runs");
        vm.warp(wall0 + 40 days);
        assertEq(vault.previewAccrued(), a, "yield to the pot frozen with the game");
        assertEq(vault.harvest(), a, "harvest pays only game-time yield");
    }

    function test_Gate_YieldVault_ResumesAfterStall() public {
        clock.set(wall0 + 10 days); vm.warp(wall0 + 10 days);
        uint256 a = vault.previewAccrued();
        vm.warp(wall0 + 40 days);
        clock.set(wall0 + 20 days); vm.warp(wall0 + 50 days);
        assertApproxEqRel(vault.previewAccrued(), 2 * a, 1e12, "ten more game days, not forty");
    }
}
