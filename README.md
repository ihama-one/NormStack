# NormStack

**Version:** 1.0.0

NormStack governs community-standards evolution through transparent rule-making and content-guideline ratification. It enables communities to propose, discuss, vote on, and ratify content guidelines and behavioral norms entirely on-chain. Proposals follow a structured lifecycle (Draft -> Active -> Ratified/Rejected) with quorum enforcement and approval thresholds.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Governance Parameters](#governance-parameters)
- [Contract Functions](#contract-functions)
  - [Membership Management](#membership-management)
  - [Proposal Lifecycle](#proposal-lifecycle)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [License](#license)

---

## Overview

NormStack is a Clarity smart contract deployed on the Stacks blockchain. It provides a decentralized governance framework for communities that need to establish, evolve, and enforce shared standards. All proposals, votes, and ratified guidelines are recorded on-chain, ensuring full transparency and auditability.

The contract implements a membership-gated governance model: only registered community members may submit proposals and cast votes, while the contract owner retains administrative privileges for member management.

---

## Features

- **Open Membership** -- Any principal can join the community. The contract owner can also add members directly.
- **Proposal Lifecycle Management** -- Proposals move through a well-defined state machine: Draft, Active, Ratified, or Rejected.
- **On-Chain Voting** -- Members cast for-or-against votes that are permanently recorded and publicly verifiable.
- **Quorum Enforcement** -- A configurable percentage of community members must participate for a vote to be valid.
- **Approval Threshold** -- A configurable percentage of votes must be in favor for a proposal to pass.
- **Ratified Guidelines Registry** -- Approved proposals are stored in a dedicated registry with sequential IDs for easy enumeration.
- **Voluntary Exit** -- Members can leave the community at any time, which adjusts the active member count used for quorum calculations.

---

## Architecture

### Data Model

| Map / Variable | Purpose |
|---|---|
| `members` | Maps each principal to their join date and active status |
| `proposals` | Maps a sequential uint ID to full proposal metadata (title, description, category, status, vote tallies) |
| `votes` | Maps a composite key of (proposal-id, voter) to the voter's position |
| `ratified-guidelines` | Maps a sequential uint ID to the proposal ID and ratification block height |
| `proposal-count` | Running count of all proposals ever submitted |
| `member-count` | Running count of currently active members |
| `guideline-count` | Running count of ratified guidelines |

### Proposal State Machine

```
  submit-proposal        activate-proposal         finalize-proposal
       |                       |                         |
       v                       v                         v
    [DRAFT] ───────────> [ACTIVE] ──────────────> [RATIFIED]
                                  │                      
                                  └──────────────> [REJECTED]
```

- **DRAFT (0):** Initial state. The proposal exists but voting has not started.
- **ACTIVE (1):** Voting is open. Members can cast votes until `voting-ends-at` block height is reached.
- **RATIFIED (2):** The proposal met both quorum and approval thresholds and is recorded as an official guideline.
- **REJECTED (3):** The proposal failed to meet quorum, failed to meet the approval threshold, or both.

---

## Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `VOTING-PERIOD` | 144 blocks | Approximately 1 day assuming ~10-minute block times |
| `QUORUM-THRESHOLD` | 20% | Minimum percentage of active members who must vote for finalization to succeed |
| `APPROVAL-THRESHOLD` | 60% | Minimum percentage of cast votes that must be in favor for ratification |

---

## Contract Functions

### Membership Management

#### `join-community`

```clarity
(define-public (join-community))
```

**Parameters:** None

**Purpose:** Allows any principal to register as a community member. Records the block height at which they joined and sets their status to active. Increments the global member count.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-ALREADY-MEMBER (u1008)` -- The caller is already registered (active or inactive).

---

#### `add-member`

```clarity
(define-public (add-member (account principal)))
```

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `account` | `principal` | The principal address to register as a member |

**Purpose:** Allows the contract owner to directly add a member to the community. Useful for bootstrapping initial membership or onboarding members through an administrative process.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED (u1001)` -- Caller is not the contract owner.
- `ERR-ALREADY-MEMBER (u1008)` -- The account is already registered.

---

#### `leave-community`

```clarity
(define-public (leave-community))
```

**Parameters:** None

**Purpose:** Allows an active member to voluntarily leave the community. Sets their membership status to inactive and decrements the global member count. This affects quorum calculations for all future proposal finalizations.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-MEMBER (u1009)` -- Caller is not a registered member or is already inactive.

---

### Proposal Lifecycle

#### `submit-proposal`

```clarity
(define-public (submit-proposal
    (title (string-utf8 100))
    (description (string-utf8 500))
    (category (string-utf8 50))
))
```

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `title` | `string-utf8 100` | Short title for the proposed guideline (must be non-empty) |
| `description` | `string-utf8 500` | Detailed description of the proposed norm or rule (must be non-empty) |
| `category` | `string-utf8 50` | Classification label (e.g., "content-moderation", "code-of-conduct") |

**Purpose:** Creates a new proposal in DRAFT status. Only active community members can submit proposals. The proposal is assigned a sequential ID and records the proposer's address and the current block height.

**Returns:** `(ok uint)` -- The new proposal's ID.

**Errors:**
- `ERR-NOT-MEMBER (u1009)` -- Caller is not an active community member.
- `ERR-INVALID-INPUT (u1007)` -- Title or description is empty.

---

#### `activate-proposal`

```clarity
(define-public (activate-proposal (proposal-id uint)))
```

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to activate |

**Purpose:** Transitions a proposal from DRAFT to ACTIVE status, opening it for voting. Sets the `voting-ends-at` field to the current block height plus the `VOTING-PERIOD` (144 blocks). Only the original proposer or the contract owner may activate a proposal.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-PROPOSAL-NOT-FOUND (u1002)` -- No proposal exists with the given ID.
- `ERR-NOT-AUTHORIZED (u1001)` -- Caller is neither the proposer nor the contract owner.
- `ERR-INVALID-STATUS (u1005)` -- Proposal is not in DRAFT status.

---

#### `vote`

```clarity
(define-public (vote (proposal-id uint) (in-favor bool)))
```

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to vote on |
| `in-favor` | `bool` | `true` to vote in favor, `false` to vote against |

**Purpose:** Casts a vote on an active proposal. Each member may vote exactly once per proposal. The vote is recorded in the `votes` map and the proposal's tally counters are updated. Voting is only permitted while the proposal is in ACTIVE status and the current block height has not exceeded `voting-ends-at`.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-PROPOSAL-NOT-FOUND (u1002)` -- No proposal exists with the given ID.
- `ERR-NOT-MEMBER (u1009)` -- Caller is not an active community member.
- `ERR-VOTING-CLOSED (u1004)` -- Proposal is not active or the voting period has ended.
- `ERR-ALREADY-VOTED (u1003)` -- Caller has already voted on this proposal.

---

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)))
```

**Parameters:**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to finalize |

**Purpose:** Resolves a proposal after its voting period has ended. Any principal may call this function. The function calculates the quorum percentage (total voters / active members) and the approval percentage (votes for / total votes). If both the quorum threshold (20%) and approval threshold (60%) are met, the proposal is ratified and added to the `ratified-guidelines` registry. Otherwise, the proposal is rejected.

**Returns:** `(ok uint)` -- The resulting status code: `u2` for RATIFIED or `u3` for REJECTED.

**Errors:**
- `ERR-PROPOSAL-NOT-FOUND (u1002)` -- No proposal exists with the given ID.
- `ERR-INVALID-STATUS (u1005)` -- Proposal is not in ACTIVE status.
- `ERR-VOTING-STILL-ACTIVE (u1010)` -- The voting period has not yet ended.

---

### Read-Only Functions

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint)))
```

Returns the full proposal record for the given ID, or `none` if not found. The returned tuple includes: `title`, `description`, `category`, `proposer`, `status`, `created-at`, `voting-ends-at`, `votes-for`, `votes-against`, and `total-voters`.

---

#### `get-proposal-count`

```clarity
(define-read-only (get-proposal-count))
```

Returns the total number of proposals that have been submitted.

---

#### `get-member-info`

```clarity
(define-read-only (get-member-info (account principal)))
```

Returns the membership record for the given principal, or `none` if not registered. The returned tuple includes `joined-at` and `is-active`.

---

#### `get-member-count`

```clarity
(define-read-only (get-member-count))
```

Returns the current number of active community members.

---

#### `get-vote`

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal)))
```

Returns the vote record for a specific voter on a specific proposal, or `none` if the voter has not voted. The returned tuple includes `in-favor`.

---

#### `get-ratified-guideline`

```clarity
(define-read-only (get-ratified-guideline (guideline-id uint)))
```

Returns the ratified guideline entry at the given sequential index, or `none` if not found. The returned tuple includes `proposal-id` and `ratified-at`.

---

#### `get-guideline-count`

```clarity
(define-read-only (get-guideline-count))
```

Returns the total number of ratified guidelines.

---

#### `is-voting-open`

```clarity
(define-read-only (is-voting-open (proposal-id uint)))
```

Returns `true` if the proposal exists, is in ACTIVE status, and the current block height has not exceeded `voting-ends-at`. Returns `false` otherwise.

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u1001` | `ERR-NOT-AUTHORIZED` | Caller lacks permission for the requested action |
| `u1002` | `ERR-PROPOSAL-NOT-FOUND` | No proposal exists with the specified ID |
| `u1003` | `ERR-ALREADY-VOTED` | Caller has already voted on this proposal |
| `u1004` | `ERR-VOTING-CLOSED` | Voting period has ended or proposal is not active |
| `u1005` | `ERR-INVALID-STATUS` | Proposal is not in the expected status for this operation |
| `u1006` | `ERR-QUORUM-NOT-MET` | Reserved for future use |
| `u1007` | `ERR-INVALID-INPUT` | Title or description is empty |
| `u1008` | `ERR-ALREADY-MEMBER` | Principal is already registered as a member |
| `u1009` | `ERR-NOT-MEMBER` | Principal is not an active community member |
| `u1010` | `ERR-VOTING-STILL-ACTIVE` | Cannot finalize a proposal while voting is still open |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)

### Project Setup

1. Create a new Clarinet project:

```bash
clarinet new normstack
cd normstack
```

2. Create the contract file:

```bash
clarinet contract new normstack
```

3. Replace the contents of `contracts/normstack.clar` with the NormStack contract source code.

4. Verify the contract syntax:

```bash
clarinet check
```

---

## Testing

### Running Tests with Clarinet

1. Write test cases in `tests/normstack.test.ts` (or `.js`). A basic test structure:

```typescript
import { describe, it, expect } from "vitest";
import { Cl } from "@stacks/transactions";

describe("NormStack", () => {
  it("allows a user to join the community", () => {
    const accounts = simnet.getAccounts();
    const wallet1 = accounts.get("wallet_1")!;

    const result = simnet.callPublicFn(
      "normstack",
      "join-community",
      [],
      wallet1
    );

    expect(result.result).toBeOk(Cl.bool(true));
  });

  it("allows a member to submit a proposal", () => {
    const accounts = simnet.getAccounts();
    const wallet1 = accounts.get("wallet_1")!;

    simnet.callPublicFn("normstack", "join-community", [], wallet1);

    const result = simnet.callPublicFn(
      "normstack",
      "submit-proposal",
      [
        Cl.stringUtf8("No Spam Policy"),
        Cl.stringUtf8("Members shall not post unsolicited commercial content."),
        Cl.stringUtf8("content-moderation"),
      ],
      wallet1
    );

    expect(result.result).toBeOk(Cl.uint(1));
  });
});
```

2. Run the test suite:

```bash
clarinet test
```

3. Launch an interactive console session for manual testing:

```bash
clarinet console
```

In the console, you can invoke functions directly:

```clarity
(contract-call? .normstack join-community)
(contract-call? .normstack submit-proposal u"No Spam Policy" u"Members shall not post unsolicited commercial content." u"content-moderation")
(contract-call? .normstack get-proposal u1)
```

---

## Deployment

### Testnet Deployment

1. Configure your deployment plan in `deployments/default.testnet-plan.yaml`, ensuring the contract path and sender address are correct.

2. Generate a deployment plan (if not already present):

```bash
clarinet deployments generate --testnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

4. Monitor the transaction on the [Stacks Explorer (Testnet)](https://explorer.stacks.co/?chain=testnet) using the transaction ID returned by the deployment command.

### Mainnet Deployment

1. Generate the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

2. Review the plan in `deployments/default.mainnet-plan.yaml`. Verify the deployer address, contract name, and estimated fees.

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

**Important:** The `CONTRACT-OWNER` is set to `tx-sender` at deployment time. The principal that deploys the contract will permanently hold owner privileges. Ensure you deploy from the intended administrative address.

---

## Usage Examples

### Full Governance Workflow

1. **Contract owner bootstraps membership:**

```clarity
(contract-call? .normstack add-member 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKQ9V6CET)
```

2. **A community member joins:**

```clarity
(contract-call? .normstack join-community)
```

3. **A member submits a proposal:**

```clarity
(contract-call? .normstack submit-proposal
  u"Hate Speech Policy"
  u"Content that promotes violence or discrimination based on protected characteristics is prohibited."
  u"content-moderation"
)
;; Returns (ok u1)
```

4. **The proposer activates voting:**

```clarity
(contract-call? .normstack activate-proposal u1)
```

5. **Members cast their votes during the voting period:**

```clarity
(contract-call? .normstack vote u1 true)   ;; vote in favor
(contract-call? .normstack vote u1 false)  ;; vote against
```

6. **After the voting period ends (144 blocks later), anyone finalizes:**

```clarity
(contract-call? .normstack finalize-proposal u1)
;; Returns (ok u2) if ratified, (ok u3) if rejected
```

7. **Query ratified guidelines:**

```clarity
(contract-call? .normstack get-guideline-count)
(contract-call? .normstack get-ratified-guideline u1)
```

---

## License

This project is open source. See the repository for licensing details.