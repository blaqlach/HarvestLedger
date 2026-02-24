;; HarvestLedger
;; Tokenizes grain and cereal batches at origin.
;; On-chain attestation layer for agricultural provenance and quality scoring.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-BATCH-NOT-FOUND       (err u102))
(define-constant ERR-BATCH-ALREADY-EXISTS  (err u103))
(define-constant ERR-INVALID-QUANTITY      (err u104))
(define-constant ERR-INVALID-SCORE        (err u105))
(define-constant ERR-ATTESTOR-NOT-FOUND    (err u106))
(define-constant ERR-ATTESTOR-EXISTS       (err u107))
(define-constant ERR-BATCH-FINALIZED       (err u108))
(define-constant ERR-TRANSFER-FAILED       (err u109))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u110))
(define-constant ERR-INVALID-GRADE        (err u111))
(define-constant ERR-SELF-TRANSFER         (err u112))

;; Grain types
(define-constant GRAIN-WHEAT   u1)
(define-constant GRAIN-CORN    u2)
(define-constant GRAIN-RICE    u3)
(define-constant GRAIN-BARLEY  u4)
(define-constant GRAIN-OATS    u5)
(define-constant GRAIN-SORGHUM u6)
(define-constant GRAIN-RYE     u7)

;; Grade tiers (1=Premium, 2=Grade-A, 3=Grade-B, 4=Standard, 5=Feed)
(define-constant GRADE-PREMIUM  u1)
(define-constant GRADE-A        u2)
(define-constant GRADE-B        u3)
(define-constant GRADE-STANDARD u4)
(define-constant GRADE-FEED     u5)

;; Max quality score (0-100)
(define-constant MAX-QUALITY-SCORE u100)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var next-batch-id uint u1)
(define-data-var total-batches uint u0)
(define-data-var total-supply uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core batch record
(define-map batches
  { batch-id: uint }
  {
    producer: principal,
    grain-type: uint,
    quantity-kg: uint,
    harvest-block: uint,
    origin-region: (string-ascii 64),
    farm-id: (string-ascii 32),
    grade: uint,
    quality-score: uint,
    moisture-pct: uint,        ;; stored as integer x10, e.g. 145 = 14.5%
    protein-pct: uint,         ;; stored as integer x10
    test-weight: uint,         ;; kg/hl x10
    finalized: bool,
    notes: (string-ascii 256)
  }
)

;; Tokenized balances: how many kg of a batch a principal holds
(define-map batch-balances
  { batch-id: uint, holder: principal }
  { balance: uint }
)

;; Total outstanding tokens per batch
(define-map batch-token-supply
  { batch-id: uint }
  { total: uint }
)

;; Approved attestors (certified quality inspectors / labs)
(define-map attestors
  { attestor: principal }
  {
    name: (string-ascii 64),
    accreditation-id: (string-ascii 32),
    active: bool,
    registered-block: uint
  }
)

;; Attestation records per batch
(define-map attestations
  { batch-id: uint, attestor: principal }
  {
    quality-score: uint,
    grade: uint,
    moisture-pct: uint,
    protein-pct: uint,
    test-weight: uint,
    attested-block: uint,
    passed: bool,
    remarks: (string-ascii 256)
  }
)

;; Tracks how many attestations a batch has received
(define-map batch-attestation-count
  { batch-id: uint }
  { count: uint }
)

;; Transfer history log (indexed per batch)
(define-map transfer-log
  { batch-id: uint, index: uint }
  {
    from: principal,
    to: principal,
    quantity-kg: uint,
    transfer-block: uint
  }
)

(define-map transfer-log-count
  { batch-id: uint }
  { count: uint }
)

;; Producer -> list of batch ids (stored as a counter; clients enumerate)
(define-map producer-batch-count
  { producer: principal }
  { count: uint }
)

(define-map producer-batches
  { producer: principal, index: uint }
  { batch-id: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-active-attestor (addr principal))
  (match (map-get? attestors { attestor: addr })
    entry (get active entry)
    false
  )
)

(define-private (valid-grain-type (g uint))
  (and (>= g u1) (<= g u7))
)

(define-private (valid-grade (gr uint))
  (and (>= gr u1) (<= gr u5))
)

(define-private (get-batch-balance (batch-id uint) (holder principal))
  (default-to u0
    (get balance (map-get? batch-balances { batch-id: batch-id, holder: holder }))
  )
)

(define-private (set-batch-balance (batch-id uint) (holder principal) (amount uint))
  (map-set batch-balances
    { batch-id: batch-id, holder: holder }
    { balance: amount }
  )
)

(define-private (get-batch-total-supply (batch-id uint))
  (default-to u0
    (get total (map-get? batch-token-supply { batch-id: batch-id }))
  )
)

(define-private (log-transfer (batch-id uint) (from principal) (to principal) (qty uint))
  (let
    (
      (idx (default-to u0 (get count (map-get? transfer-log-count { batch-id: batch-id }))))
    )
    (map-set transfer-log
      { batch-id: batch-id, index: idx }
      {
        from: from,
        to: to,
        quantity-kg: qty,
        transfer-block: stacks-block-height
      }
    )
    (map-set transfer-log-count
      { batch-id: batch-id }
      { count: (+ idx u1) }
    )
  )
)

(define-private (record-producer-batch (producer principal) (batch-id uint))
  (let
    (
      (idx (default-to u0 (get count (map-get? producer-batch-count { producer: producer }))))
    )
    (map-set producer-batches
      { producer: producer, index: idx }
      { batch-id: batch-id }
    )
    (map-set producer-batch-count
      { producer: producer }
      { count: (+ idx u1) }
    )
  )
)

;; ============================================================
;; ATTESTOR MANAGEMENT (owner only)
;; ============================================================

(define-public (register-attestor
    (addr principal)
    (name (string-ascii 64))
    (accreditation-id (string-ascii 32))
  )
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? attestors { attestor: addr })) ERR-ATTESTOR-EXISTS)
    (map-set attestors
      { attestor: addr }
      {
        name: name,
        accreditation-id: accreditation-id,
        active: true,
        registered-block: stacks-block-height
      }
    )
    (ok addr)
  )
)

(define-public (deactivate-attestor (addr principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? attestors { attestor: addr })) ERR-ATTESTOR-NOT-FOUND)
    (map-set attestors
      { attestor: addr }
      (merge (unwrap-panic (map-get? attestors { attestor: addr }))
             { active: false })
    )
    (ok addr)
  )
)

(define-public (reactivate-attestor (addr principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? attestors { attestor: addr })) ERR-ATTESTOR-NOT-FOUND)
    (map-set attestors
      { attestor: addr }
      (merge (unwrap-panic (map-get? attestors { attestor: addr }))
             { active: true })
    )
    (ok addr)
  )
)

;; ============================================================
;; BATCH REGISTRATION
;; ============================================================

;; Producers register a new grain batch. This mints batch tokens
;; equal to quantity-kg to the producer's address.
(define-public (register-batch
    (grain-type uint)
    (quantity-kg uint)
    (origin-region (string-ascii 64))
    (farm-id (string-ascii 32))
    (notes (string-ascii 256))
  )
  (let
    (
      (batch-id (var-get next-batch-id))
    )
    (asserts! (valid-grain-type grain-type) ERR-INVALID-GRADE)
    (asserts! (> quantity-kg u0) ERR-INVALID-QUANTITY)
    ;; Store the batch record
    (map-set batches
      { batch-id: batch-id }
      {
        producer: tx-sender,
        grain-type: grain-type,
        quantity-kg: quantity-kg,
        harvest-block: stacks-block-height,
        origin-region: origin-region,
        farm-id: farm-id,
        grade: u0,          ;; ungraded until attested
        quality-score: u0,  ;; unscored until attested
        moisture-pct: u0,
        protein-pct: u0,
        test-weight: u0,
        finalized: false,
        notes: notes
      }
    )
    ;; Mint tokens: producer holds full quantity
    (set-batch-balance batch-id tx-sender quantity-kg)
    (map-set batch-token-supply
      { batch-id: batch-id }
      { total: quantity-kg }
    )
    (map-set batch-attestation-count
      { batch-id: batch-id }
      { count: u0 }
    )
    (map-set transfer-log-count
      { batch-id: batch-id }
      { count: u0 }
    )
    ;; Index the batch under the producer
    (record-producer-batch tx-sender batch-id)
    ;; Update global counters
    (var-set next-batch-id (+ batch-id u1))
    (var-set total-batches (+ (var-get total-batches) u1))
    (var-set total-supply (+ (var-get total-supply) quantity-kg))
    (ok batch-id)
  )
)

;; ============================================================
;; ATTESTATION
;; ============================================================

;; Certified attestors submit quality reports for a batch.
;; Multiple attestors can attest the same batch.
(define-public (attest-batch
    (batch-id uint)
    (quality-score uint)
    (grade uint)
    (moisture-pct uint)
    (protein-pct uint)
    (test-weight uint)
    (passed bool)
    (remarks (string-ascii 256))
  )
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
      (attest-count (default-to u0 (get count (map-get? batch-attestation-count { batch-id: batch-id }))))
    )
    (asserts! (is-active-attestor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get finalized batch)) ERR-BATCH-FINALIZED)
    (asserts! (<= quality-score MAX-QUALITY-SCORE) ERR-INVALID-SCORE)
    (asserts! (valid-grade grade) ERR-INVALID-GRADE)
    ;; Record the attestation
    (map-set attestations
      { batch-id: batch-id, attestor: tx-sender }
      {
        quality-score: quality-score,
        grade: grade,
        moisture-pct: moisture-pct,
        protein-pct: protein-pct,
        test-weight: test-weight,
        attested-block: stacks-block-height,
        passed: passed,
        remarks: remarks
      }
    )
    (map-set batch-attestation-count
      { batch-id: batch-id }
      { count: (+ attest-count u1) }
    )
    ;; Update the batch with the latest attestation values
    (map-set batches
      { batch-id: batch-id }
      (merge batch
        {
          grade: grade,
          quality-score: quality-score,
          moisture-pct: moisture-pct,
          protein-pct: protein-pct,
          test-weight: test-weight
        }
      )
    )
    (ok batch-id)
  )
)

;; Finalize a batch - locks it against further attestation updates.
;; Only the batch producer can finalize their own batch.
(define-public (finalize-batch (batch-id uint))
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get producer batch)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get finalized batch)) ERR-BATCH-FINALIZED)
    (map-set batches
      { batch-id: batch-id }
      (merge batch { finalized: true })
    )
    (ok batch-id)
  )
)

;; ============================================================
;; TOKEN TRANSFERS
;; ============================================================

;; Transfer batch tokens (kg units) from caller to recipient.
(define-public (transfer-batch
    (batch-id uint)
    (to principal)
    (quantity-kg uint)
  )
  (let
    (
      (sender-balance (get-batch-balance batch-id tx-sender))
    )
    (asserts! (is-some (map-get? batches { batch-id: batch-id })) ERR-BATCH-NOT-FOUND)
    (asserts! (not (is-eq tx-sender to)) ERR-SELF-TRANSFER)
    (asserts! (> quantity-kg u0) ERR-INVALID-QUANTITY)
    (asserts! (>= sender-balance quantity-kg) ERR-INSUFFICIENT-BALANCE)
    ;; Debit sender
    (set-batch-balance batch-id tx-sender (- sender-balance quantity-kg))
    ;; Credit recipient
    (set-batch-balance batch-id to
      (+ (get-batch-balance batch-id to) quantity-kg)
    )
    ;; Append transfer log entry
    (log-transfer batch-id tx-sender to quantity-kg)
    (ok true)
  )
)

;; Burn tokens - used when physical grain is consumed or destroyed.
(define-public (burn-batch-tokens (batch-id uint) (quantity-kg uint))
  (let
    (
      (holder-balance (get-batch-balance batch-id tx-sender))
      (current-supply (get-batch-total-supply batch-id))
    )
    (asserts! (is-some (map-get? batches { batch-id: batch-id })) ERR-BATCH-NOT-FOUND)
    (asserts! (> quantity-kg u0) ERR-INVALID-QUANTITY)
    (asserts! (>= holder-balance quantity-kg) ERR-INSUFFICIENT-BALANCE)
    (set-batch-balance batch-id tx-sender (- holder-balance quantity-kg))
    (map-set batch-token-supply
      { batch-id: batch-id }
      { total: (- current-supply quantity-kg) }
    )
    (var-set total-supply (- (var-get total-supply) quantity-kg))
    (log-transfer batch-id tx-sender CONTRACT-OWNER quantity-kg)
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY QUERIES
;; ============================================================

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-batch-balance-of (batch-id uint) (holder principal))
  (ok (get-batch-balance batch-id holder))
)

(define-read-only (get-batch-supply (batch-id uint))
  (ok (get-batch-total-supply batch-id))
)

(define-read-only (get-attestation (batch-id uint) (attestor principal))
  (map-get? attestations { batch-id: batch-id, attestor: attestor })
)

(define-read-only (get-attestation-count (batch-id uint))
  (ok (default-to u0 (get count (map-get? batch-attestation-count { batch-id: batch-id }))))
)

(define-read-only (get-attestor-info (addr principal))
  (map-get? attestors { attestor: addr })
)

(define-read-only (get-transfer-entry (batch-id uint) (index uint))
  (map-get? transfer-log { batch-id: batch-id, index: index })
)

(define-read-only (get-transfer-count (batch-id uint))
  (ok (default-to u0 (get count (map-get? transfer-log-count { batch-id: batch-id }))))
)

(define-read-only (get-producer-batch-count (producer principal))
  (ok (default-to u0 (get count (map-get? producer-batch-count { producer: producer }))))
)

(define-read-only (get-producer-batch-at (producer principal) (index uint))
  (map-get? producer-batches { producer: producer, index: index })
)

(define-read-only (get-total-batches)
  (ok (var-get total-batches))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-next-batch-id)
  (ok (var-get next-batch-id))
)

;; Returns a provenance summary for a batch combining core fields
;; and the count of attestations for quick consumer-facing lookups.
(define-read-only (get-provenance-summary (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    batch
      (ok {
        batch-id: batch-id,
        producer: (get producer batch),
        grain-type: (get grain-type batch),
        quantity-kg: (get quantity-kg batch),
        harvest-block: (get harvest-block batch),
        origin-region: (get origin-region batch),
        farm-id: (get farm-id batch),
        grade: (get grade batch),
        quality-score: (get quality-score batch),
        moisture-pct: (get moisture-pct batch),
        protein-pct: (get protein-pct batch),
        test-weight: (get test-weight batch),
        finalized: (get finalized batch),
        attestation-count: (default-to u0
          (get count (map-get? batch-attestation-count { batch-id: batch-id }))
        ),
        circulating-supply: (get-batch-total-supply batch-id)
      })
    ERR-BATCH-NOT-FOUND
  )
)

;; Convenience check: returns true if a batch has at least one
;; passing attestation from the specified attestor.
(define-read-only (is-batch-certified (batch-id uint) (attestor principal))
  (match (map-get? attestations { batch-id: batch-id, attestor: attestor })
    record (ok (get passed record))
    (ok false)
  )
)
