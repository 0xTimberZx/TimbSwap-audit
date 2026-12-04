# Audit scope: contracts that hold, move or pay out other people's funds

Base commit: `dcdeb3c` (TimbSwap, 4 December 2026). This snapshot replaces `70ff33f` (base `df37e3f`). This branch removes everything that is not needed to read or test the scoped contracts: the website, keepers, other deploy scripts, farms, governance, vesting and the token layer.

Solidity 0.8.24, Foundry, OpenZeppelin v5. Build with `forge build`; run the tests with `forge test`.

## In scope (nSLOC counted as non-blank, non-comment lines)

| Contract | Why it is in scope | nSLOC |
|---|---|---|
| `GameRegistry` | Holds ticket principal (ETH, and TIMBS when enabled); refunds, lapse and forfeit paths | 899 |
| `PrizeEscrow` | Holds the prize pot; pays winners and the protocol cut | 87 |
| `TimbPrize` | Settlement and winner payout: claims, protocol cut, harvest into the pot; signals the game clock | 622 |
| `TimbSwapPair` | Holds pool liquidity; swap, mint and burn accounting | 235 |
| `TimbSwapRouter` | Users approve it and send it funds; swaps, liquidity, fee and nudge logic | 837 |
| `TimbSwapFactory` | Creates the pairs (CREATE2) and sets fee recipients | 119 |
| `VRFEntropy` | Randomness source the prize reads through an interface | 156 |
| `TimbYieldVault` | Yield reserve the prize harvests from; accrues on game time | 180 |
| `ActivityClock` (new) | Game time: freezes 59:59 after a segment starts unless a new one starts | 40 |
| `GameClock` (new) | Shared time source for the emission contracts (`GameClocked`) | 28 |
| `scripts/PotCarry.sol` | Moves an unpaid pot between game generations | 121 |
| `scripts/FreshEntropy.sol` | Re-points a prize to a new entropy source in a migration | 11 |

Total in scope: about 3,335 nSLOC. The game contracts alone (`GameRegistry`, `PrizeEscrow`, `TimbPrize`) are about 1,608.

## Changes since the previous snapshot (`70ff33f`)

About 230 nSLOC added or changed in scope.

| Change | Files | nSLOC added or changed |
|---|---|---|
| Game clock: emissions freeze while the game is stalled (TimbSwap `dcdeb3c`) | `ActivityClock`, `GameClock` (new); `TimbPrize` (setter and gas-capped, try/caught signal at each segment start); `TimbYieldVault` (accrues on game time, `setActivityClock`) | about 97 |
| Ticket-backed free nudges with a public pool, TS-055 (`ccb36a8`) | `TimbSwapRouter` | about 91 |
| Final-arm pot snapshot: inflows after the last segment arms roll to the next round (`6965ce8`) | `TimbPrize` | about 18 |
| A round's live-entrant count is fixed once it is in play (`d56e077`) | `GameRegistry` | 13 |
| Retired-prize release: revoke in one run, carry in the next (`4194593`) | `scripts/PotCarry.sol` | 11 |

The last four are listed in section 7 of the known-issues document v2.1 ("Added since the bounty log closed"). The game clock is described in the known-issues update sent with this snapshot.

## Included only so the tests build (out of scope)

| Contract | Role in the tests |
|---|---|
| `TimbTreasury` | Receives fees; tests fund the pot through it |
| `GasFaucet` | Faucet payouts, funded separately from the treasury |

These hold the team's own funds, not other users', and are not part of the review. Findings that depend on them are welcome as context only.

## Tests

`tests/` holds the unit, money-path and invariant suites for the scoped contracts (401 tests, all passing at this snapshot). New since `70ff33f`: `GameClockGate`, `PrizeArmedPotSnapshot`, `RegistryLiveEntrants`, `VRFEntropyAdmin`, `VRFEntropyRerequestCap`; updated: `MigrationUnclaimedCarry`, `RouterFreeNudge`.

`GameClockGate` here covers the clock against the real game and the yield vault. Its staking, LP farm, boost farm and boost rewarder tests are in the main repository, since those contracts are not in this branch.

## Not deployed in the beta

Staking, farms, governance, vesting, lock vaults and the airdrop are not part of the beta and are not in this branch. `TimbStaking`, `TimbFarm`, `TimbBoostFarm` and `BoostRewarder` also read the game clock; together with `TimbAirdropDistributor` they are being quoted separately.

## Known issues

Provided separately in the handover pack.
