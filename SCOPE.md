# Audit scope: the ETH beta, what players touch on day one

Base commit: `fcffee1` (TimbSwap, 14 December 2026). This snapshot replaces `559ebe8` (base `dcdeb3c`). No contract logic has changed since `559ebe8`. The only edits to existing contracts are comment-only: one line in the `TimbYieldVault` header, and the stale "design stub" header in `GasFaucet` (the same wording as TimbSwap `409879e`). This snapshot also adds `EligibleTokenRegistry`, and the `GasFaucet` and registry tests, for the light review below.

This branch removes everything that is not needed to read or test the scoped contracts: the website, keepers, other deploy scripts, farms, governance, vesting and the token layer.

Solidity 0.8.24, Foundry, OpenZeppelin v5. Build with `forge build`; run the tests with `forge test`.

Every contract in P0 is deployed fresh from this commit for the beta, so the deployed bytecode matches the source reviewed here.

## P0: full review

These are the contracts a player's funds pass through on day one of the beta.

| Contract | Why it is in scope | nSLOC |
|---|---|---|
| `GameRegistry` | Holds ticket principal (ETH in the beta; TIMBS tickets stay off); refunds, lapse and forfeit paths | 899 |
| `PrizeEscrow` | Holds the prize pot; pays winners and the protocol cut | 87 |
| `TimbPrize` | Settlement and winner payout: claims, protocol cut, harvest into the pot | 622 |
| `TimbSwapPair` | Holds pool liquidity; swap, mint and burn accounting | 235 |
| `TimbSwapRouter` | Users approve it and send it funds; swaps, liquidity, fee and nudge logic | 837 |
| `TimbSwapFactory` | Creates the pairs (CREATE2) and sets fee recipients | 119 |
| `VRFEntropy` | Randomness source the prize reads through an interface | 156 |
| `TimbYieldVault` | Yield reserve the prize harvests from | 180 |
| `GameClock` | `GameClocked` base the contracts above inherit; returns `block.timestamp` while no clock is set | 28 |

About 3,163 nSLOC.

## P0: light review

Please keep these in P0 and review them lightly, but only if that doesn't change the P0 price or days. If it does, tell us and we'll take them out.

| Contract | Why | nSLOC |
|---|---|---|
| `GasFaucet` | Pays players a daily gas top-up per active ticket, from ETH the team funds. It holds no player deposits. | 267 |
| `EligibleTokenRegistry` | Owner-set list of tokens whose swaps can nudge the game; read by the router (`TimbPrize` stores the address but does not call it) | 94 |
| `scripts/PotCarry.sol` | Moves an unpaid pot between game generations (a migration, not used at launch) | 121 |
| `scripts/FreshEntropy.sol` | Re-points a prize to a new entropy source in a migration | 11 |

About 493 nSLOC.

## Deferred: not live in the beta

| Contract | Why it waits |
|---|---|
| `ActivityClock` (40 nSLOC) | The game clock is not wired at launch. No beta deploy step sets it, so `TimbPrize` skips the clock signal and the yield vault accrues on block time. It goes live with the TIMBS launch and moves to that phase. |
| Staking, farms, boost, lock vaults, governance, vesting, the TIMBS token and the airdrop | Not deployed or not reachable by players in the beta (the airdrop is paused at deploy). Not in this branch; quoted separately. |

## Beta settings, for context

- Ticket: 0.001 ETH, refundable. ETH only.
- Protocol cut: 0.
- Refund window: 12 rounds (about 3 days), set at deploy with `setRefundWindowRounds(12)` before any ticket exists; the same 12 carries into the TIMBS launch. A late winner's deadline is at most 14 rounds after their last eligible round. Lapsed principal goes 100% to the pot.
- Extra rounds: free, up to 6.
- Max entrants per string: 100.
- Free nudges: 10 per ticket per segment; any wallet can take up to 3 a segment from a public pool that grows by 10 per ticket in play.
- Ownership stays with the team during the beta and moves to a timelock and multisig at the TIMBS launch.

## Changes since the previous snapshot (`559ebe8`)

| Change | Files |
|---|---|
| Comment only: header wording | `TimbYieldVault` (one line); `GasFaucet` (the stale "design stub, unaudited" header, as in TimbSwap `409879e`) |
| Added for the light review | `EligibleTokenRegistry`; tests `EligibleTokenRegistry`, `GasFaucet`, `GasFaucetMoneyPaths` |
| Scope split into P0 full, P0 light and deferred | `SCOPE.md` |

## Included only so the tests build (out of scope)

| Contract | Role in the tests |
|---|---|
| `TimbTreasury` | Receives fees; tests fund the pot through it. Holds the team's own funds. |

## Tests

`tests/` holds the unit, money-path and invariant suites (465 tests, all passing at this snapshot). New since `559ebe8`: `EligibleTokenRegistry`, `GasFaucet`, `GasFaucetMoneyPaths`.

`GameClockGate` covers the clock against the real game and the yield vault, for the later phase. Its staking, LP farm, boost farm and boost rewarder tests are in the main repository, since those contracts are not in this branch.

## Known issues

Provided separately in the handover pack.
