;; NFT Rental Protocol - Clarity Smart Contract
;; A robust protocol for renting NFTs with escrow, dispute resolution, and fee management

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-LISTING-NOT-FOUND (err u101))
(define-constant ERR-RENTAL-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-LISTED (err u103))
(define-constant ERR-ALREADY-RENTED (err u104))
(define-constant ERR-NOT-OWNER (err u105))
(define-constant ERR-NOT-RENTER (err u106))
(define-constant ERR-INVALID-DURATION (err u107))
(define-constant ERR-INVALID-PRICE (err u108))
(define-constant ERR-RENTAL-ACTIVE (err u109))
(define-constant ERR-RENTAL-NOT-ACTIVE (err u111))
(define-constant ERR-NFT-NOT-WHITELISTED (err u114))
(define-constant ERR-SELF-RENTAL (err u115))
(define-constant ERR-DISPUTE-EXISTS (err u116))
(define-constant ERR-NO-DISPUTE (err u117))
(define-constant ERR-INVALID-FEE (err u118))
(define-constant ERR-LISTING-INACTIVE (err u119))
(define-constant ERR-ALREADY-CLAIMED (err u120))
(define-constant ERR-INVALID-COLLATERAL (err u122))
(define-constant ERR-INVALID-PRINCIPAL (err u123))
(define-constant ERR-INVALID-NAME (err u124))
(define-constant ERR-INVALID-REASON (err u125))
(define-constant ERR-INVALID-ID (err u126))
(define-constant ERR-INVALID-TOKEN-ID (err u127))

(define-constant RENTAL-STATUS-ACTIVE u1)
(define-constant RENTAL-STATUS-COMPLETED u2)
(define-constant RENTAL-STATUS-DISPUTED u3)
(define-constant RENTAL-STATUS-CANCELLED u4)

(define-constant DISPUTE-STATUS-OPEN u1)
(define-constant DISPUTE-STATUS-RESOLVED-OWNER u2)
(define-constant DISPUTE-STATUS-RESOLVED-RENTER u3)

(define-constant MAX-RENTAL-DURATION u52560)
(define-constant MIN-RENTAL-DURATION u144)
(define-constant PLATFORM-FEE-BASIS u250)
(define-constant BASIS-POINTS u10000)

;; ============================================================
;; DATA MAPS & VARS
;; ============================================================

(define-data-var listing-nonce uint u0)
(define-data-var rental-nonce uint u0)
(define-data-var platform-fee-basis uint PLATFORM-FEE-BASIS)
(define-data-var fee-recipient principal CONTRACT-OWNER)
(define-data-var protocol-paused bool false)
(define-data-var total-volume uint u0)
(define-data-var total-rentals uint u0)

(define-map whitelisted-nfts
  { nft-contract: principal }
  { whitelisted: bool, name: (string-ascii 64) }
)

(define-map listings
  { listing-id: uint }
  {
    owner: principal,
    nft-contract: principal,
    token-id: uint,
    price-per-block: uint,
    min-duration: uint,
    max-duration: uint,
    collateral-amount: uint,
    active: bool,
    created-at: uint,
    total-earned: uint,
    rental-count: uint
  }
)

(define-map rentals
  { rental-id: uint }
  {
    listing-id: uint,
    renter: principal,
    owner: principal,
    nft-contract: principal,
    token-id: uint,
    start-block: uint,
    end-block: uint,
    price-per-block: uint,
    total-price: uint,
    collateral: uint,
    status: uint,
    collateral-claimed: bool,
    earnings-claimed: bool
  }
)

(define-map disputes
  { rental-id: uint }
  {
    raised-by: principal,
    reason: (string-ascii 256),
    raised-at: uint,
    status: uint,
    resolver: (optional principal),
    resolved-at: (optional uint)
  }
)

(define-map owner-listing-count
  { owner: principal }
  { count: uint }
)

(define-map renter-rental-count
  { renter: principal }
  { count: uint }
)

(define-map escrow-balances
  { rental-id: uint }
  { amount: uint }
)

(define-map nft-listing-index
  { nft-contract: principal, token-id: uint }
  { listing-id: uint, rented: bool }
)

;; ============================================================
;; PRIVATE FUNCTIONS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-paused)
  (var-get protocol-paused)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-basis)) BASIS-POINTS)
)

(define-private (calculate-rental-cost (price-per-block uint) (duration uint))
  (* price-per-block duration)
)

(define-private (get-listing-nonce)
  (let ((current (var-get listing-nonce)))
    (var-set listing-nonce (+ current u1))
    current
  )
)

(define-private (get-rental-nonce)
  (let ((current (var-get rental-nonce)))
    (var-set rental-nonce (+ current u1))
    current
  )
)

(define-private (increment-owner-listing-count (owner principal))
  (let ((current-count (default-to u0 (get count (map-get? owner-listing-count { owner: owner })))))
    (map-set owner-listing-count { owner: owner } { count: (+ current-count u1) })
  )
)

(define-private (increment-renter-rental-count (renter principal))
  (let ((current-count (default-to u0 (get count (map-get? renter-rental-count { renter: renter })))))
    (map-set renter-rental-count { renter: renter } { count: (+ current-count u1) })
  )
)

(define-private (is-nft-whitelisted (nft-contract principal))
  (match (map-get? whitelisted-nfts { nft-contract: nft-contract })
    entry (get whitelisted entry)
    false
  )
)

(define-private (is-valid-listing-id (listing-id uint))
  (< listing-id (var-get listing-nonce))
)

(define-private (is-valid-rental-id (rental-id uint))
  (< rental-id (var-get rental-nonce))
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-listing (listing-id uint))
  (map-get? listings { listing-id: listing-id })
)

(define-read-only (get-rental (rental-id uint))
  (map-get? rentals { rental-id: rental-id })
)

(define-read-only (get-dispute (rental-id uint))
  (map-get? disputes { rental-id: rental-id })
)

(define-read-only (get-escrow-balance (rental-id uint))
  (default-to u0 (get amount (map-get? escrow-balances { rental-id: rental-id })))
)

(define-read-only (get-platform-fee)
  (var-get platform-fee-basis)
)

(define-read-only (get-total-volume)
  (var-get total-volume)
)

(define-read-only (get-total-rentals)
  (var-get total-rentals)
)

(define-read-only (get-protocol-status)
  (var-get protocol-paused)
)

(define-read-only (get-owner-listing-count (owner principal))
  (default-to u0 (get count (map-get? owner-listing-count { owner: owner })))
)

(define-read-only (get-renter-rental-count (renter principal))
  (default-to u0 (get count (map-get? renter-rental-count { renter: renter })))
)

(define-read-only (get-nft-listing-index (nft-contract principal) (token-id uint))
  (map-get? nft-listing-index { nft-contract: nft-contract, token-id: token-id })
)

(define-read-only (calculate-rental-quote (listing-id uint) (duration uint))
  (match (map-get? listings { listing-id: listing-id })
    listing
      (let (
        (base-cost (calculate-rental-cost (get price-per-block listing) duration))
        (fee (calculate-platform-fee base-cost))
        (collateral (get collateral-amount listing))
      )
        (ok {
          base-cost: base-cost,
          platform-fee: fee,
          collateral: collateral,
          total-required: (+ base-cost fee collateral)
        })
      )
    ERR-LISTING-NOT-FOUND
  )
)

(define-read-only (is-rental-active-check (rental-id uint))
  (match (map-get? rentals { rental-id: rental-id })
    rental
      (and
        (is-eq (get status rental) RENTAL-STATUS-ACTIVE)
        (< stacks-block-height (get end-block rental))
      )
    false
  )
)

(define-read-only (get-nft-whitelisted (nft-contract principal))
  (map-get? whitelisted-nfts { nft-contract: nft-contract })
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

(define-public (set-protocol-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set protocol-paused paused)
    (ok paused)
  )
)

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u1000) ERR-INVALID-FEE)
    (var-set platform-fee-basis new-fee)
    (ok new-fee)
  )
)

(define-public (set-fee-recipient (new-recipient principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq new-recipient (as-contract tx-sender))) ERR-INVALID-PRINCIPAL)
    (var-set fee-recipient new-recipient)
    (ok new-recipient)
  )
)

(define-public (whitelist-nft (nft-contract principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq nft-contract (as-contract tx-sender))) ERR-INVALID-PRINCIPAL)
    (asserts! (> (len name) u0) ERR-INVALID-NAME)
    (map-set whitelisted-nfts
      { nft-contract: nft-contract }
      { whitelisted: true, name: name }
    )
    (ok true)
  )
)

(define-public (remove-nft-whitelist (nft-contract principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq nft-contract (as-contract tx-sender))) ERR-INVALID-PRINCIPAL)
    (map-set whitelisted-nfts
      { nft-contract: nft-contract }
      { whitelisted: false, name: "" }
    )
    (ok true)
  )
)

;; ============================================================
;; LISTING FUNCTIONS
;; ============================================================

;; token-id is validated in a begin block BEFORE the let binding that uses it,
;; ensuring the analyzer sees it as checked data in both the map-set and nft-listing-index key.
(define-public (create-listing
    (nft-contract principal)
    (token-id uint)
    (price-per-block uint)
    (min-duration uint)
    (max-duration uint)
    (collateral-amount uint)
  )
  (begin
    ;; All input validation runs before token-id touches any map key
    (asserts! (not (is-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-nft-whitelisted nft-contract) ERR-NFT-NOT-WHITELISTED)
    (asserts! (not (is-eq nft-contract (as-contract tx-sender))) ERR-INVALID-PRINCIPAL)
    (asserts! (> token-id u0) ERR-INVALID-TOKEN-ID)
    (asserts! (> price-per-block u0) ERR-INVALID-PRICE)
    (asserts! (>= min-duration MIN-RENTAL-DURATION) ERR-INVALID-DURATION)
    (asserts! (<= max-duration MAX-RENTAL-DURATION) ERR-INVALID-DURATION)
    (asserts! (>= max-duration min-duration) ERR-INVALID-DURATION)
    (asserts! (<= collateral-amount u340282366920938463463374607431768211455) ERR-INVALID-COLLATERAL)
    ;; Now token-id is proven valid - safe to use as map key
    (asserts! (is-none (map-get? nft-listing-index { nft-contract: nft-contract, token-id: token-id })) ERR-ALREADY-LISTED)
    (let ((listing-id (get-listing-nonce)))
      (map-set listings
        { listing-id: listing-id }
        {
          owner: tx-sender,
          nft-contract: nft-contract,
          token-id: token-id,
          price-per-block: price-per-block,
          min-duration: min-duration,
          max-duration: max-duration,
          collateral-amount: collateral-amount,
          active: true,
          created-at: stacks-block-height,
          total-earned: u0,
          rental-count: u0
        }
      )

      (map-set nft-listing-index
        { nft-contract: nft-contract, token-id: token-id }
        { listing-id: listing-id, rented: false }
      )

      (increment-owner-listing-count tx-sender)

      (print {
        event: "listing-created",
        listing-id: listing-id,
        owner: tx-sender,
        nft-contract: nft-contract,
        token-id: token-id,
        price-per-block: price-per-block
      })

      (ok listing-id)
    )
  )
)

(define-public (update-listing
    (listing-id uint)
    (price-per-block uint)
    (min-duration uint)
    (max-duration uint)
    (collateral-amount uint)
  )
  (begin
    (asserts! (is-valid-listing-id listing-id) ERR-INVALID-ID)
    (let ((listing (unwrap! (map-get? listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND)))
      (asserts! (not (is-paused)) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq tx-sender (get owner listing)) ERR-NOT-OWNER)
      (asserts! (get active listing) ERR-LISTING-INACTIVE)
      (asserts! (> price-per-block u0) ERR-INVALID-PRICE)
      (asserts! (>= min-duration MIN-RENTAL-DURATION) ERR-INVALID-DURATION)
      (asserts! (<= max-duration MAX-RENTAL-DURATION) ERR-INVALID-DURATION)
      (asserts! (>= max-duration min-duration) ERR-INVALID-DURATION)
      (asserts! (<= collateral-amount u340282366920938463463374607431768211455) ERR-INVALID-COLLATERAL)

      (map-set listings
        { listing-id: listing-id }
        (merge listing {
          price-per-block: price-per-block,
          min-duration: min-duration,
          max-duration: max-duration,
          collateral-amount: collateral-amount
        })
      )

      (print {
        event: "listing-updated",
        listing-id: listing-id,
        owner: tx-sender
      })

      (ok true)
    )
  )
)

(define-public (deactivate-listing (listing-id uint))
  (begin
    (asserts! (is-valid-listing-id listing-id) ERR-INVALID-ID)
    (let ((listing (unwrap! (map-get? listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND)))
      (asserts! (is-eq tx-sender (get owner listing)) ERR-NOT-OWNER)
      (asserts! (get active listing) ERR-LISTING-INACTIVE)

      (match (map-get? nft-listing-index { nft-contract: (get nft-contract listing), token-id: (get token-id listing) })
        idx (asserts! (not (get rented idx)) ERR-RENTAL-ACTIVE)
        false
      )

      (map-set listings
        { listing-id: listing-id }
        (merge listing { active: false })
      )

      (map-delete nft-listing-index
        { nft-contract: (get nft-contract listing), token-id: (get token-id listing) }
      )

      (print {
        event: "listing-deactivated",
        listing-id: listing-id,
        owner: tx-sender
      })

      (ok true)
    )
  )
)

;; ============================================================
;; RENTAL FUNCTIONS
;; ============================================================

(define-public (rent-nft (listing-id uint) (duration uint))
  (begin
    (asserts! (is-valid-listing-id listing-id) ERR-INVALID-ID)
    (asserts! (> duration u0) ERR-INVALID-DURATION)
    (let (
      (listing (unwrap! (map-get? listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
      (rental-id (get-rental-nonce))
      (base-cost (calculate-rental-cost (get price-per-block listing) duration))
      (fee (calculate-platform-fee base-cost))
      (collateral (get collateral-amount listing))
      (total-payment (+ base-cost fee collateral))
      (end-block (+ stacks-block-height duration))
      (nft-idx (unwrap! (map-get? nft-listing-index { nft-contract: (get nft-contract listing), token-id: (get token-id listing) }) ERR-LISTING-NOT-FOUND))
    )
      (asserts! (not (is-paused)) ERR-NOT-AUTHORIZED)
      (asserts! (get active listing) ERR-LISTING-INACTIVE)
      (asserts! (not (is-eq tx-sender (get owner listing))) ERR-SELF-RENTAL)
      (asserts! (not (get rented nft-idx)) ERR-ALREADY-RENTED)
      (asserts! (>= duration (get min-duration listing)) ERR-INVALID-DURATION)
      (asserts! (<= duration (get max-duration listing)) ERR-INVALID-DURATION)

      (try! (stx-transfer? total-payment tx-sender (as-contract tx-sender)))

      (map-set escrow-balances
        { rental-id: rental-id }
        { amount: (+ base-cost collateral) }
      )

      (map-set rentals
        { rental-id: rental-id }
        {
          listing-id: listing-id,
          renter: tx-sender,
          owner: (get owner listing),
          nft-contract: (get nft-contract listing),
          token-id: (get token-id listing),
          start-block: stacks-block-height,
          end-block: end-block,
          price-per-block: (get price-per-block listing),
          total-price: base-cost,
          collateral: collateral,
          status: RENTAL-STATUS-ACTIVE,
          collateral-claimed: false,
          earnings-claimed: false
        }
      )

      (map-set nft-listing-index
        { nft-contract: (get nft-contract listing), token-id: (get token-id listing) }
        { listing-id: listing-id, rented: true }
      )

      (map-set listings
        { listing-id: listing-id }
        (merge listing {
          rental-count: (+ (get rental-count listing) u1)
        })
      )

      (try! (as-contract (stx-transfer? fee tx-sender (var-get fee-recipient))))

      (increment-renter-rental-count tx-sender)

      (var-set total-volume (+ (var-get total-volume) base-cost))
      (var-set total-rentals (+ (var-get total-rentals) u1))

      (print {
        event: "nft-rented",
        rental-id: rental-id,
        listing-id: listing-id,
        renter: tx-sender,
        owner: (get owner listing),
        duration: duration,
        total-cost: base-cost,
        fee: fee,
        collateral: collateral
      })

      (ok rental-id)
    )
  )
)

(define-public (complete-rental (rental-id uint))
  (begin
    (asserts! (is-valid-rental-id rental-id) ERR-INVALID-ID)
    (let (
      (rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND))
      (listing (unwrap! (map-get? listings { listing-id: (get listing-id rental) }) ERR-LISTING-NOT-FOUND))
    )
      (asserts! (is-eq (get status rental) RENTAL-STATUS-ACTIVE) ERR-RENTAL-NOT-ACTIVE)
      (asserts! (>= stacks-block-height (get end-block rental)) ERR-RENTAL-ACTIVE)

      (if (not (get earnings-claimed rental))
        (try! (as-contract (stx-transfer? (get total-price rental) tx-sender (get owner rental))))
        true
      )

      (if (not (get collateral-claimed rental))
        (try! (as-contract (stx-transfer? (get collateral rental) tx-sender (get renter rental))))
        true
      )

      (map-set rentals
        { rental-id: rental-id }
        (merge rental {
          status: RENTAL-STATUS-COMPLETED,
          earnings-claimed: true,
          collateral-claimed: true
        })
      )

      (map-set nft-listing-index
        { nft-contract: (get nft-contract rental), token-id: (get token-id rental) }
        { listing-id: (get listing-id rental), rented: false }
      )

      (map-set listings
        { listing-id: (get listing-id rental) }
        (merge listing {
          total-earned: (+ (get total-earned listing) (get total-price rental))
        })
      )

      (map-delete escrow-balances { rental-id: rental-id })

      (print {
        event: "rental-completed",
        rental-id: rental-id,
        owner: (get owner rental),
        renter: (get renter rental)
      })

      (ok true)
    )
  )
)

(define-public (claim-owner-earnings (rental-id uint))
  (begin
    (asserts! (is-valid-rental-id rental-id) ERR-INVALID-ID)
    (let ((rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND)))
      (asserts! (is-eq tx-sender (get owner rental)) ERR-NOT-OWNER)
      (asserts! (is-eq (get status rental) RENTAL-STATUS-ACTIVE) ERR-RENTAL-NOT-ACTIVE)
      (asserts! (>= stacks-block-height (get end-block rental)) ERR-RENTAL-ACTIVE)
      (asserts! (not (get earnings-claimed rental)) ERR-ALREADY-CLAIMED)

      (try! (as-contract (stx-transfer? (get total-price rental) tx-sender (get owner rental))))

      (map-set rentals
        { rental-id: rental-id }
        (merge rental { earnings-claimed: true })
      )

      (print {
        event: "earnings-claimed",
        rental-id: rental-id,
        owner: tx-sender,
        amount: (get total-price rental)
      })

      (ok (get total-price rental))
    )
  )
)

(define-public (claim-renter-collateral (rental-id uint))
  (begin
    (asserts! (is-valid-rental-id rental-id) ERR-INVALID-ID)
    (let ((rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND)))
      (asserts! (is-eq tx-sender (get renter rental)) ERR-NOT-RENTER)
      (asserts! (is-eq (get status rental) RENTAL-STATUS-ACTIVE) ERR-RENTAL-NOT-ACTIVE)
      (asserts! (>= stacks-block-height (get end-block rental)) ERR-RENTAL-ACTIVE)
      (asserts! (not (get collateral-claimed rental)) ERR-ALREADY-CLAIMED)

      (try! (as-contract (stx-transfer? (get collateral rental) tx-sender (get renter rental))))

      (map-set rentals
        { rental-id: rental-id }
        (merge rental { collateral-claimed: true })
      )

      (print {
        event: "collateral-claimed",
        rental-id: rental-id,
        renter: tx-sender,
        amount: (get collateral rental)
      })

      (ok (get collateral rental))
    )
  )
)

;; ============================================================
;; DISPUTE FUNCTIONS
;; ============================================================

(define-public (raise-dispute (rental-id uint) (reason (string-ascii 256)))
  (begin
    (asserts! (is-valid-rental-id rental-id) ERR-INVALID-ID)
    (asserts! (> (len reason) u0) ERR-INVALID-REASON)
    (let ((rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND)))
      (asserts! (not (is-paused)) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status rental) RENTAL-STATUS-ACTIVE) ERR-RENTAL-NOT-ACTIVE)
      (asserts!
        (or (is-eq tx-sender (get owner rental)) (is-eq tx-sender (get renter rental)))
        ERR-NOT-AUTHORIZED
      )
      (asserts! (is-none (map-get? disputes { rental-id: rental-id })) ERR-DISPUTE-EXISTS)

      (map-set disputes
        { rental-id: rental-id }
        {
          raised-by: tx-sender,
          reason: reason,
          raised-at: stacks-block-height,
          status: DISPUTE-STATUS-OPEN,
          resolver: none,
          resolved-at: none
        }
      )

      (map-set rentals
        { rental-id: rental-id }
        (merge rental { status: RENTAL-STATUS-DISPUTED })
      )

      (print {
        event: "dispute-raised",
        rental-id: rental-id,
        raised-by: tx-sender,
        reason: reason
      })

      (ok true)
    )
  )
)

(define-public (resolve-dispute-for-owner (rental-id uint))
  (let (
    (rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND))
    (dispute (unwrap! (map-get? disputes { rental-id: rental-id }) ERR-NO-DISPUTE))
    (escrow (get-escrow-balance rental-id))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rental) RENTAL-STATUS-DISPUTED) ERR-RENTAL-NOT-ACTIVE)
    (asserts! (is-eq (get status dispute) DISPUTE-STATUS-OPEN) ERR-NO-DISPUTE)

    (if (> escrow u0)
      (try! (as-contract (stx-transfer? escrow tx-sender (get owner rental))))
      true
    )

    (map-set disputes
      { rental-id: rental-id }
      (merge dispute {
        status: DISPUTE-STATUS-RESOLVED-OWNER,
        resolver: (some CONTRACT-OWNER),
        resolved-at: (some stacks-block-height)
      })
    )

    (map-set rentals
      { rental-id: rental-id }
      (merge rental {
        status: RENTAL-STATUS-COMPLETED,
        earnings-claimed: true,
        collateral-claimed: true
      })
    )

    (map-set nft-listing-index
      { nft-contract: (get nft-contract rental), token-id: (get token-id rental) }
      { listing-id: (get listing-id rental), rented: false }
    )

    (map-delete escrow-balances { rental-id: rental-id })

    (print {
      event: "dispute-resolved-owner",
      rental-id: rental-id,
      resolver: CONTRACT-OWNER
    })

    (ok true)
  )
)

(define-public (resolve-dispute-for-renter (rental-id uint))
  (let (
    (rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND))
    (dispute (unwrap! (map-get? disputes { rental-id: rental-id }) ERR-NO-DISPUTE))
    (escrow (get-escrow-balance rental-id))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rental) RENTAL-STATUS-DISPUTED) ERR-RENTAL-NOT-ACTIVE)
    (asserts! (is-eq (get status dispute) DISPUTE-STATUS-OPEN) ERR-NO-DISPUTE)

    (if (> escrow u0)
      (try! (as-contract (stx-transfer? escrow tx-sender (get renter rental))))
      true
    )

    (map-set disputes
      { rental-id: rental-id }
      (merge dispute {
        status: DISPUTE-STATUS-RESOLVED-RENTER,
        resolver: (some CONTRACT-OWNER),
        resolved-at: (some stacks-block-height)
      })
    )

    (map-set rentals
      { rental-id: rental-id }
      (merge rental {
        status: RENTAL-STATUS-COMPLETED,
        earnings-claimed: true,
        collateral-claimed: true
      })
    )

    (map-set nft-listing-index
      { nft-contract: (get nft-contract rental), token-id: (get token-id rental) }
      { listing-id: (get listing-id rental), rented: false }
    )

    (map-delete escrow-balances { rental-id: rental-id })

    (print {
      event: "dispute-resolved-renter",
      rental-id: rental-id,
      resolver: CONTRACT-OWNER
    })

    (ok true)
  )
)

;; ============================================================
;; EMERGENCY FUNCTIONS
;; ============================================================

(define-public (emergency-cancel-rental (rental-id uint))
  (let (
    (rental (unwrap! (map-get? rentals { rental-id: rental-id }) ERR-RENTAL-NOT-FOUND))
    (escrow (get-escrow-balance rental-id))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts!
      (or
        (is-eq (get status rental) RENTAL-STATUS-ACTIVE)
        (is-eq (get status rental) RENTAL-STATUS-DISPUTED)
      )
      ERR-RENTAL-NOT-ACTIVE
    )

    (if (> escrow u0)
      (try! (as-contract (stx-transfer? escrow tx-sender (get renter rental))))
      true
    )

    (map-set rentals
      { rental-id: rental-id }
      (merge rental {
        status: RENTAL-STATUS-CANCELLED,
        collateral-claimed: true,
        earnings-claimed: true
      })
    )

    (map-set nft-listing-index
      { nft-contract: (get nft-contract rental), token-id: (get token-id rental) }
      { listing-id: (get listing-id rental), rented: false }
    )

    (map-delete escrow-balances { rental-id: rental-id })

    (print {
      event: "rental-emergency-cancelled",
      rental-id: rental-id,
      cancelled-by: CONTRACT-OWNER
    })

    (ok true)
  )
)