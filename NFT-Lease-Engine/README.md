# NFT Rental Protocol

A Clarity smart contract deployed on the Stacks blockchain that enables peer-to-peer NFT rentals with escrow-backed payments, collateral management, dispute resolution, and protocol-level fee handling.

---

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Constants](#constants)
- [Data Structures](#data-structures)
- [Public Functions](#public-functions)
  - [Admin Functions](#admin-functions)
  - [Listing Functions](#listing-functions)
  - [Rental Functions](#rental-functions)
  - [Dispute Functions](#dispute-functions)
  - [Emergency Functions](#emergency-functions)
- [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Rental Lifecycle](#rental-lifecycle)
- [Fee Model](#fee-model)
- [Security Considerations](#security-considerations)

---

## Overview

The NFT Rental Protocol allows NFT owners to list their tokens for rent at a price-per-block rate. Renters pay upfront into an escrow held by the contract. Upon rental completion, the owner claims earnings and the renter reclaims their collateral. All NFT contracts must be whitelisted by the contract owner before listings can be created.

Key features:

- Per-block rental pricing with configurable duration windows
- Escrow-backed payments held in the contract
- Optional collateral to protect owners against misuse
- Dispute mechanism with admin-controlled resolution
- Emergency cancellation with full renter refund
- Protocol pause capability for incident response
- On-chain volume and rental count tracking

---

## Architecture

```
CONTRACT-OWNER
      |
      |-- whitelist-nft()
      |-- set-platform-fee()
      |-- set-fee-recipient()
      |-- set-protocol-paused()
      |-- resolve-dispute-for-owner()
      |-- resolve-dispute-for-renter()
      |-- emergency-cancel-rental()
      |
NFT OWNER
      |
      |-- create-listing()
      |-- update-listing()
      |-- deactivate-listing()
      |-- claim-owner-earnings()
      |-- raise-dispute()
      |
RENTER
      |
      |-- rent-nft()
      |-- complete-rental()
      |-- claim-renter-collateral()
      |-- raise-dispute()
```

---

## Constants

| Constant | Value | Description |
|---|---|---|
| `MIN-RENTAL-DURATION` | `u144` | Minimum rental length (~1 day at 10-min blocks) |
| `MAX-RENTAL-DURATION` | `u52560` | Maximum rental length (~1 year) |
| `PLATFORM-FEE-BASIS` | `u250` | Default platform fee: 2.5% (in basis points) |
| `BASIS-POINTS` | `u10000` | Divisor for fee calculations |
| `RENTAL-STATUS-ACTIVE` | `u1` | Rental is currently active |
| `RENTAL-STATUS-COMPLETED` | `u2` | Rental ended normally |
| `RENTAL-STATUS-DISPUTED` | `u3` | Rental is under dispute |
| `RENTAL-STATUS-CANCELLED` | `u4` | Rental was emergency-cancelled |
| `DISPUTE-STATUS-OPEN` | `u1` | Dispute awaiting resolution |
| `DISPUTE-STATUS-RESOLVED-OWNER` | `u2` | Dispute resolved in owner's favor |
| `DISPUTE-STATUS-RESOLVED-RENTER` | `u3` | Dispute resolved in renter's favor |

---

## Data Structures

### listings

Stores all NFT rental listings indexed by `listing-id`.

| Field | Type | Description |
|---|---|---|
| `owner` | `principal` | Address of the NFT owner |
| `nft-contract` | `principal` | Contract address of the NFT |
| `token-id` | `uint` | Token ID of the listed NFT |
| `price-per-block` | `uint` | STX cost per block |
| `min-duration` | `uint` | Minimum rental duration in blocks |
| `max-duration` | `uint` | Maximum rental duration in blocks |
| `collateral-amount` | `uint` | Required collateral in microSTX |
| `active` | `bool` | Whether the listing is accepting rentals |
| `created-at` | `uint` | Block height at creation |
| `total-earned` | `uint` | Cumulative STX earned from this listing |
| `rental-count` | `uint` | Total number of completed rentals |

### rentals

Stores all rental instances indexed by `rental-id`.

| Field | Type | Description |
|---|---|---|
| `listing-id` | `uint` | Reference to the source listing |
| `renter` | `principal` | Address of the renter |
| `owner` | `principal` | Address of the NFT owner |
| `nft-contract` | `principal` | NFT contract address |
| `token-id` | `uint` | Token ID being rented |
| `start-block` | `uint` | Block height when rental began |
| `end-block` | `uint` | Block height when rental expires |
| `price-per-block` | `uint` | Locked-in price at time of rental |
| `total-price` | `uint` | Total base cost (price x duration) |
| `collateral` | `uint` | Collateral amount held in escrow |
| `status` | `uint` | Current rental status code |
| `collateral-claimed` | `bool` | Whether renter has claimed collateral |
| `earnings-claimed` | `bool` | Whether owner has claimed earnings |

### disputes

Stores open and resolved disputes indexed by `rental-id`.

| Field | Type | Description |
|---|---|---|
| `raised-by` | `principal` | Party that initiated the dispute |
| `reason` | `string-ascii 256` | Dispute description |
| `raised-at` | `uint` | Block height when raised |
| `status` | `uint` | Dispute status code |
| `resolver` | `optional principal` | Admin who resolved it |
| `resolved-at` | `optional uint` | Block height of resolution |

### escrow-balances

Holds the sum of `total-price + collateral` for each active rental. Deleted upon completion, resolution, or emergency cancellation.

### nft-listing-index

Prevents duplicate listings for the same NFT. Maps `(nft-contract, token-id)` to `(listing-id, rented)`.

---

## Public Functions

### Admin Functions

#### `set-protocol-paused (paused bool)`

Pauses or unpauses the protocol. When paused, listing creation, rentals, and dispute raising are blocked.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok bool)`

#### `set-platform-fee (new-fee uint)`

Updates the platform fee in basis points. Maximum allowed value is `u1000` (10%).

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok uint)`

#### `set-fee-recipient (new-recipient principal)`

Updates the address that receives platform fees. Cannot be set to the contract itself.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok principal)`

#### `whitelist-nft (nft-contract principal) (name string-ascii 64)`

Adds an NFT contract to the whitelist, enabling listings for its tokens. Name must be non-empty.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok true)`

#### `remove-nft-whitelist (nft-contract principal)`

Removes an NFT contract from the whitelist. Existing listings for that contract are not automatically deactivated.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok true)`

---

### Listing Functions

#### `create-listing (nft-contract principal) (token-id uint) (price-per-block uint) (min-duration uint) (max-duration uint) (collateral-amount uint)`

Creates a new rental listing for an NFT. The NFT contract must be whitelisted. The token must not already be listed. `token-id` must be greater than `u0`.

Duration constraints: `min-duration >= 144`, `max-duration <= 52560`, `max-duration >= min-duration`.

- Caller: NFT owner (any principal)
- Returns: `(ok listing-id)`

#### `update-listing (listing-id uint) (price-per-block uint) (min-duration uint) (max-duration uint) (collateral-amount uint)`

Updates pricing and duration parameters on an existing active listing. The listing must not currently be rented.

- Caller: Listing owner only
- Returns: `(ok true)`

#### `deactivate-listing (listing-id uint)`

Permanently deactivates a listing and removes the NFT from the listing index. Cannot be called while the NFT is actively rented.

- Caller: Listing owner only
- Returns: `(ok true)`

---

### Rental Functions

#### `rent-nft (listing-id uint) (duration uint)`

Rents an NFT for a specified number of blocks. The renter pays `(price-per-block * duration) + platform-fee + collateral` upfront. The platform fee is immediately forwarded to the fee recipient. The remaining amount (base cost + collateral) is held in escrow.

The renter cannot be the same principal as the listing owner.

- Caller: Any principal (not the listing owner)
- Returns: `(ok rental-id)`

#### `complete-rental (rental-id uint)`

Completes a rental after its `end-block` has passed. Releases earnings to the owner and collateral to the renter. Can be called by any principal once the block height condition is met. Updates the listing's `total-earned` and resets the NFT's rented status.

- Caller: Any principal
- Returns: `(ok true)`

#### `claim-owner-earnings (rental-id uint)`

Allows the owner to independently claim their earnings after a rental expires without triggering full completion. Does not release collateral.

- Caller: Rental owner only
- Returns: `(ok amount)`

#### `claim-renter-collateral (rental-id uint)`

Allows the renter to independently claim their collateral after a rental expires without triggering full completion. Does not release earnings.

- Caller: Rental renter only
- Returns: `(ok amount)`

---

### Dispute Functions

#### `raise-dispute (rental-id uint) (reason string-ascii 256)`

Raises a dispute on an active rental. Transitions rental status to `RENTAL-STATUS-DISPUTED`, freezing all claims. Only one dispute can exist per rental. Either the owner or the renter can raise a dispute.

- Caller: Rental owner or renter
- Returns: `(ok true)`

#### `resolve-dispute-for-owner (rental-id uint)`

Resolves an open dispute in the owner's favor. Transfers the full escrow balance (base cost + collateral) to the owner, marks both `earnings-claimed` and `collateral-claimed` as true, and resets the NFT's rented status.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok true)`

#### `resolve-dispute-for-renter (rental-id uint)`

Resolves an open dispute in the renter's favor. Transfers the full escrow balance (base cost + collateral) to the renter, marks both claims as true, and resets the NFT's rented status.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok true)`

---

### Emergency Functions

#### `emergency-cancel-rental (rental-id uint)`

Cancels an active or disputed rental and refunds the full escrow balance to the renter. Sets rental status to `RENTAL-STATUS-CANCELLED`. This is a last-resort admin action intended for protocol incidents or unrecoverable states.

- Caller: `CONTRACT-OWNER` only
- Returns: `(ok true)`

---

## Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-listing` | `listing-id uint` | `(optional listing)` |
| `get-rental` | `rental-id uint` | `(optional rental)` |
| `get-dispute` | `rental-id uint` | `(optional dispute)` |
| `get-escrow-balance` | `rental-id uint` | `uint` |
| `get-platform-fee` | none | `uint` |
| `get-total-volume` | none | `uint` |
| `get-total-rentals` | none | `uint` |
| `get-protocol-status` | none | `bool` |
| `get-owner-listing-count` | `owner principal` | `uint` |
| `get-renter-rental-count` | `renter principal` | `uint` |
| `get-nft-listing-index` | `nft-contract principal`, `token-id uint` | `(optional index-entry)` |
| `get-nft-whitelisted` | `nft-contract principal` | `(optional whitelist-entry)` |
| `calculate-rental-quote` | `listing-id uint`, `duration uint` | `(ok { base-cost, platform-fee, collateral, total-required })` |
| `is-rental-active-check` | `rental-id uint` | `bool` |

---

## Error Reference

| Error Constant | Code | Triggered When |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks required permissions or protocol is paused |
| `ERR-LISTING-NOT-FOUND` | `u101` | Listing ID does not exist |
| `ERR-RENTAL-NOT-FOUND` | `u102` | Rental ID does not exist |
| `ERR-ALREADY-LISTED` | `u103` | NFT token is already listed |
| `ERR-ALREADY-RENTED` | `u104` | NFT token is currently rented |
| `ERR-NOT-OWNER` | `u105` | Caller is not the listing or rental owner |
| `ERR-NOT-RENTER` | `u106` | Caller is not the rental renter |
| `ERR-INVALID-DURATION` | `u107` | Duration outside allowed range or constraints |
| `ERR-INVALID-PRICE` | `u108` | Price is zero or invalid |
| `ERR-RENTAL-ACTIVE` | `u109` | Rental has not expired yet |
| `ERR-RENTAL-NOT-ACTIVE` | `u111` | Rental is not in the expected active/disputed status |
| `ERR-NFT-NOT-WHITELISTED` | `u114` | NFT contract has not been whitelisted |
| `ERR-SELF-RENTAL` | `u115` | Owner attempted to rent their own listing |
| `ERR-DISPUTE-EXISTS` | `u116` | A dispute already exists for this rental |
| `ERR-NO-DISPUTE` | `u117` | No open dispute found for this rental |
| `ERR-INVALID-FEE` | `u118` | Fee exceeds maximum of 1000 basis points |
| `ERR-LISTING-INACTIVE` | `u119` | Listing is deactivated |
| `ERR-ALREADY-CLAIMED` | `u120` | Earnings or collateral already claimed |
| `ERR-INVALID-COLLATERAL` | `u122` | Collateral exceeds maximum uint value |
| `ERR-INVALID-PRINCIPAL` | `u123` | Principal is the contract itself |
| `ERR-INVALID-NAME` | `u124` | NFT name is empty |
| `ERR-INVALID-REASON` | `u125` | Dispute reason is empty |
| `ERR-INVALID-ID` | `u126` | Listing or rental ID is out of range |
| `ERR-INVALID-TOKEN-ID` | `u127` | Token ID is zero |

---

## Rental Lifecycle

```
create-listing()
      |
      v
  [LISTING ACTIVE]
      |
      v
  rent-nft()  <-- renter pays (base-cost + platform-fee + collateral)
      |            platform-fee immediately sent to fee-recipient
      v
  [RENTAL ACTIVE]  <-- escrow holds (base-cost + collateral)
      |
      |-- [block height >= end-block] --> complete-rental()
      |                                        |
      |                                        v
      |                                 [RENTAL COMPLETED]
      |                                 owner gets base-cost
      |                                 renter gets collateral
      |
      |-- raise-dispute() --> [RENTAL DISPUTED]
                                    |
                                    v
                        resolve-dispute-for-owner()
                              --> owner gets full escrow
                        resolve-dispute-for-renter()
                              --> renter gets full escrow
                        emergency-cancel-rental()
                              --> renter gets full escrow
                              --> status: CANCELLED
```

---

## Fee Model

The platform fee is taken at the time of `rent-nft()` and is not stored in escrow. It is immediately transferred to the `fee-recipient` address.

```
total-payment = base-cost + platform-fee + collateral

base-cost     = price-per-block * duration
platform-fee  = (base-cost * platform-fee-basis) / 10000
collateral    = listing.collateral-amount
```

At the default fee of `u250` (2.5%), a rental costing 1,000,000 microSTX in base cost would incur a platform fee of 25,000 microSTX.

The maximum configurable fee is `u1000` (10%). The fee can be set to `u0` to disable platform fees entirely.

---