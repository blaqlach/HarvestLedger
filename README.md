# HarvestLedger

On-chain tokenization and provenance attestation for grain and cereal batches. Producers register harvest batches as fungible kg-denominated tokens on Stacks. Certified attestors submit quality reports that are permanently recorded on-chain. Token holders can transfer or burn holdings as physical grain moves through the supply chain.

---

## Features

- **Batch tokenization** — each registered harvest batch mints tokens equal to its weight in kilograms, held initially by the producer
- **Provenance recording** — origin region, farm ID, harvest block, and grain type are stored immutably at registration
- **Multi-attestor quality scoring** — accredited inspectors submit independent quality scores, grade assignments, moisture, protein, and test-weight readings per batch
- **Batch finalization** — producers lock batches against further attestation updates once quality review is complete
- **Token transfers** — kg-unit tokens are transferable between principals, supporting custody chain tracking
- **Token burning** — holders burn tokens to reflect physical consumption or destruction of grain
- **Full transfer history** — every transfer is appended to an on-chain log indexed per batch
- **Provenance summary query** — single read-only call returns a complete consumer-facing snapshot of a batch

---

## Supported Grain Types

| Constant | ID |
|---|---|
| GRAIN-WHEAT | 1 |
| GRAIN-CORN | 2 |
| GRAIN-RICE | 3 |
| GRAIN-BARLEY | 4 |
| GRAIN-OATS | 5 |
| GRAIN-SORGHUM | 6 |
| GRAIN-RYE | 7 |

## Grade Tiers

| Constant | ID | Description |
|---|---|---|
| GRADE-PREMIUM | 1 | Premium |
| GRADE-A | 2 | Grade A |
| GRADE-B | 3 | Grade B |
| GRADE-STANDARD | 4 | Standard |
| GRADE-FEED | 5 | Feed |

Moisture, protein, and test-weight values are stored as integers scaled by 10. For example, a moisture reading of 14.5% is stored as `145`.

---

## Contract Functions

### Attestor Management

Only the contract owner can call these functions.

#### `register-attestor`
```
(register-attestor (addr principal) (name (string-ascii 64)) (accreditation-id (string-ascii 32)))
```
Registers a new certified attestor. The attestor is set active immediately. Fails if the principal is already registered.

| Parameter | Type | Description |
|---|---|---|
| addr | principal | Wallet address of the attestor |
| name | string-ascii 64 | Display name of the attestor or organization |
| accreditation-id | string-ascii 32 | External accreditation or license reference |

---

#### `deactivate-attestor`
```
(deactivate-attestor (addr principal))
```
Marks an existing attestor as inactive. Inactive attestors cannot submit attestations.

---

#### `reactivate-attestor`
```
(reactivate-attestor (addr principal))
```
Restores an inactive attestor to active status.

---

### Batch Registration

#### `register-batch`
```
(register-batch
  (grain-type uint)
  (quantity-kg uint)
  (origin-region (string-ascii 64))
  (farm-id (string-ascii 32))
  (notes (string-ascii 256))
)
```
Registers a new grain batch and mints tokens equal to `quantity-kg` to the caller. The batch is created in an ungraded, unfinalized state. Returns the assigned `batch-id`.

| Parameter | Type | Description |
|---|---|---|
| grain-type | uint | Grain type constant (1-7) |
| quantity-kg | uint | Batch weight in kilograms; must be greater than zero |
| origin-region | string-ascii 64 | Geographic region of harvest |
| farm-id | string-ascii 32 | Producer's internal farm identifier |
| notes | string-ascii 256 | Free-text notes |

---

### Attestation

#### `attest-batch`
```
(attest-batch
  (batch-id uint)
  (quality-score uint)
  (grade uint)
  (moisture-pct uint)
  (protein-pct uint)
  (test-weight uint)
  (passed bool)
  (remarks (string-ascii 256))
)
```
Submits a quality attestation for a batch. Caller must be an active attestor. Multiple attestors may independently attest the same batch. Each call overwrites the batch's headline quality fields with the latest attestation values. Fails if the batch is finalized.

| Parameter | Type | Description |
|---|---|---|
| batch-id | uint | Target batch |
| quality-score | uint | Score from 0 to 100 |
| grade | uint | Grade tier constant (1-5) |
| moisture-pct | uint | Moisture percentage x10 (e.g. 145 = 14.5%) |
| protein-pct | uint | Protein percentage x10 |
| test-weight | uint | Test weight in kg/hl x10 |
| passed | bool | Whether the batch passes inspection |
| remarks | string-ascii 256 | Inspector notes |

---

#### `finalize-batch`
```
(finalize-batch (batch-id uint))
```
Locks the batch against further attestation updates. Only the batch producer can call this. Irreversible.

---

### Token Operations

#### `transfer-batch`
```
(transfer-batch (batch-id uint) (to principal) (quantity-kg uint))
```
Transfers `quantity-kg` tokens of the specified batch from the caller to `to`. Appends an entry to the batch transfer log. Self-transfers are rejected.

| Parameter | Type | Description |
|---|---|---|
| batch-id | uint | Batch whose tokens are being transferred |
| to | principal | Recipient address |
| quantity-kg | uint | Amount to transfer; must be greater than zero and within caller's balance |

---

#### `burn-batch-tokens`
```
(burn-batch-tokens (batch-id uint) (quantity-kg uint))
```
Permanently destroys `quantity-kg` tokens from the caller's balance. Reduces both the batch circulating supply and the global total supply. Use when the corresponding physical grain has been consumed or destroyed.

---

### Read-Only Queries

#### `get-batch`
```
(get-batch (batch-id uint))
```
Returns the full batch record or `none` if not found.

---

#### `get-batch-balance-of`
```
(get-batch-balance-of (batch-id uint) (holder principal))
```
Returns the token balance (in kg) held by `holder` for the specified batch.

---

#### `get-batch-supply`
```
(get-batch-supply (batch-id uint))
```
Returns the current circulating token supply for a batch.

---

#### `get-attestation`
```
(get-attestation (batch-id uint) (attestor principal))
```
Returns the attestation record submitted by a specific attestor for a batch, or `none`.

---

#### `get-attestation-count`
```
(get-attestation-count (batch-id uint))
```
Returns the number of attestations recorded for a batch.

---

#### `get-attestor-info`
```
(get-attestor-info (addr principal))
```
Returns the attestor registration record for the given address, or `none`.

---

#### `get-transfer-entry`
```
(get-transfer-entry (batch-id uint) (index uint))
```
Returns a single transfer log entry by batch and index.

---

#### `get-transfer-count`
```
(get-transfer-count (batch-id uint))
```
Returns the total number of transfer log entries for a batch.

---

#### `get-producer-batch-count`
```
(get-producer-batch-count (producer principal))
```
Returns the total number of batches registered by a producer.

---

#### `get-producer-batch-at`
```
(get-producer-batch-at (producer principal) (index uint))
```
Returns the batch ID at the given index in a producer's batch list.

---

#### `get-total-batches`
```
(get-total-batches)
```
Returns the total number of batches registered across all producers.

---

#### `get-total-supply`
```
(get-total-supply)
```
Returns the global total token supply across all batches.

---

#### `get-next-batch-id`
```
(get-next-batch-id)
```
Returns the batch ID that will be assigned to the next registered batch.

---

#### `get-provenance-summary`
```
(get-provenance-summary (batch-id uint))
```
Returns a composite record combining core batch fields, current quality metrics, attestation count, and circulating supply. Intended for consumer-facing lookups.

---

#### `is-batch-certified`
```
(is-batch-certified (batch-id uint) (attestor principal))
```
Returns `true` if the specified attestor has submitted a passing attestation for the batch, `false` otherwise.

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | ERR-NOT-OWNER | Caller is not the contract owner |
| u101 | ERR-NOT-AUTHORIZED | Caller is not authorized for this action |
| u102 | ERR-BATCH-NOT-FOUND | Batch ID does not exist |
| u103 | ERR-BATCH-ALREADY-EXISTS | Batch already registered |
| u104 | ERR-INVALID-QUANTITY | Quantity must be greater than zero |
| u105 | ERR-INVALID-SCORE | Quality score exceeds maximum of 100 |
| u106 | ERR-ATTESTOR-NOT-FOUND | Attestor principal not registered |
| u107 | ERR-ATTESTOR-EXISTS | Attestor is already registered |
| u108 | ERR-BATCH-FINALIZED | Batch is locked and cannot be modified |
| u109 | ERR-TRANSFER-FAILED | Transfer operation failed |
| u110 | ERR-INSUFFICIENT-BALANCE | Caller balance is below requested amount |
| u111 | ERR-INVALID-GRADE | Grade or grain type value out of range |
| u112 | ERR-SELF-TRANSFER | Sender and recipient are the same principal |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org) 18+ (optional, for integration tests)

### Setup

```bash
# Install Clarinet via Homebrew (macOS/Linux)
brew install clarinet

# Or via direct download
# https://github.com/hirosystems/clarinet/releases

# Clone the repository
git clone https://github.com/your-org/harvest-ledger.git
cd harvest-ledger

# Verify the contract
clarinet check
```

### Project Structure

```
harvest-ledger/
  contracts/
    harvest-ledger.clar
  tests/
    harvest-ledger.test.ts
  Clarinet.toml
  README.md
```

### Running Tests

```bash
clarinet test
```

### Local Console

```bash
clarinet console
```

Inside the console you can interact with the contract directly:

```clarity
(contract-call? .harvest-ledger get-total-batches)
```

---

## Deployment

### Testnet

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

You will be prompted for the deployer private key or can configure it in `settings/Testnet.toml`.

### Mainnet

```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

Review the generated deployment plan in `deployments/` before applying. Ensure the deploying wallet holds sufficient STX to cover transaction fees.

### Post-Deployment

After deployment the deploying address becomes `CONTRACT-OWNER`. The first actions should be:

1. Register at least one attestor using `register-attestor`.
2. Verify deployment by calling `get-total-batches` and confirming a return value of `u0`.

### Stacks Explorer

Deployed contracts can be inspected at:

- Testnet: `https://explorer.hiro.so/?chain=testnet`
- Mainnet: `https://explorer.hiro.so`

Search by contract address to call read-only functions directly from the explorer UI.