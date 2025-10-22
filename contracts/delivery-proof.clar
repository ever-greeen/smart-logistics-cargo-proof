;; delivery-proof.clar
;; Confirms handovers and final delivery with signed proofs
;; Tracks scanner principal, timestamp, geohash, advancing status and emitting immutable events

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-PROOF-EXISTS (err u201))
(define-constant ERR-PROOF-NOT-FOUND (err u202))
(define-constant ERR-INVALID-STATUS (err u203))
(define-constant ERR-ALREADY-DELIVERED (err u204))
(define-constant ERR-INVALID-HANDOVER (err u205))
(define-constant ERR-INVALID-GEOHASH (err u206))

;; Scan method constants
(define-constant SCAN-METHOD-QR u1)
(define-constant SCAN-METHOD-NFC u2)
(define-constant SCAN-METHOD-MANUAL u3)

;; Proof status
(define-constant PROOF-STATUS-HANDOVER u1)
(define-constant PROOF-STATUS-CHECKPOINT u2)
(define-constant PROOF-STATUS-DELIVERED u3)
(define-constant PROOF-STATUS-EXCEPTION u4)

;; Data maps
(define-map delivery-proofs
  { proof-id: (string-ascii 64) }
  {
    cargo-id: (string-ascii 64),
    from-handler: principal,
    to-handler: principal,
    proof-status: uint,
    timestamp: uint,
    geohash: (optional (string-ascii 16)),
    scan-method: uint,
    proof-hash: (buff 32),
    signature-hash: (optional (buff 32)),
    notes: (optional (string-ascii 256)),
    created-at: uint
  }
)

(define-map cargo-proof-history
  { cargo-id: (string-ascii 64), event-index: uint }
  { proof-id: (string-ascii 64) }
)

(define-map cargo-proof-count
  { cargo-id: (string-ascii 64) }
  { count: uint }
)

(define-map final-delivery-proof
  { cargo-id: (string-ascii 64) }
  {
    proof-id: (string-ascii 64),
    delivered-at: uint,
    receiver-signature: (buff 32),
    condition-notes: (string-ascii 256)
  }
)

(define-map handler-reputation
  { handler: principal }
  {
    total-handovers: uint,
    successful-deliveries: uint,
    exceptions-raised: uint,
    last-activity: uint
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var total-proofs uint u0)
(define-data-var handover-fee uint u100000) ;; 0.1 STX

;; Authorization
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

;; Read-only functions
(define-read-only (get-proof (proof-id (string-ascii 64)))
  (map-get? delivery-proofs { proof-id: proof-id })
)

(define-read-only (get-cargo-proof-at-index (cargo-id (string-ascii 64)) (event-index uint))
  (match (map-get? cargo-proof-history { cargo-id: cargo-id, event-index: event-index })
    history (map-get? delivery-proofs { proof-id: (get proof-id history) })
    none
  )
)

(define-read-only (get-cargo-proof-count (cargo-id (string-ascii 64)))
  (default-to { count: u0 } (map-get? cargo-proof-count { cargo-id: cargo-id }))
)

(define-read-only (get-final-delivery (cargo-id (string-ascii 64)))
  (map-get? final-delivery-proof { cargo-id: cargo-id })
)

(define-read-only (get-handler-reputation (handler principal))
  (default-to 
    { total-handovers: u0, successful-deliveries: u0, exceptions-raised: u0, last-activity: u0 }
    (map-get? handler-reputation { handler: handler })
  )
)

(define-read-only (get-total-proofs)
  (var-get total-proofs)
)

(define-read-only (is-cargo-delivered (cargo-id (string-ascii 64)))
  (is-some (map-get? final-delivery-proof { cargo-id: cargo-id }))
)

;; Private helpers
(define-private (update-handler-reputation (handler principal) (is-delivery bool) (is-exception bool))
  (let (
    (current-rep (get-handler-reputation handler))
  )
    (map-set handler-reputation
      { handler: handler }
      {
        total-handovers: (+ (get total-handovers current-rep) u1),
        successful-deliveries: (if is-delivery 
          (+ (get successful-deliveries current-rep) u1) 
          (get successful-deliveries current-rep)
        ),
        exceptions-raised: (if is-exception 
          (+ (get exceptions-raised current-rep) u1) 
          (get exceptions-raised current-rep)
        ),
        last-activity: stacks-block-height
      }
    )
  )
)

(define-private (increment-cargo-proof-count (cargo-id (string-ascii 64)))
  (let (
    (current-count (get count (get-cargo-proof-count cargo-id)))
  )
    (map-set cargo-proof-count
      { cargo-id: cargo-id }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

;; Public functions
(define-public (record-handover
  (proof-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (to-handler principal)
  (geohash (optional (string-ascii 16)))
  (scan-method uint)
  (proof-hash (buff 32))
  (notes (optional (string-ascii 256)))
)
  (begin
    (asserts! (is-none (map-get? delivery-proofs { proof-id: proof-id })) ERR-PROOF-EXISTS)
    (asserts! (not (is-cargo-delivered cargo-id)) ERR-ALREADY-DELIVERED)
    (asserts! (<= scan-method SCAN-METHOD-MANUAL) ERR-INVALID-HANDOVER)
    
    ;; Create proof record
    (map-set delivery-proofs
      { proof-id: proof-id }
      {
        cargo-id: cargo-id,
        from-handler: tx-sender,
        to-handler: to-handler,
        proof-status: PROOF-STATUS-HANDOVER,
        timestamp: stacks-block-height,
        geohash: geohash,
        scan-method: scan-method,
        proof-hash: proof-hash,
        signature-hash: none,
        notes: notes,
        created-at: stacks-block-height
      }
    )
    
    ;; Add to cargo history
    (let (
      (event-index (increment-cargo-proof-count cargo-id))
    )
      (map-set cargo-proof-history
        { cargo-id: cargo-id, event-index: event-index }
        { proof-id: proof-id }
      )
    )
    
    ;; Update reputation
    (update-handler-reputation tx-sender false false)
    (var-set total-proofs (+ (var-get total-proofs) u1))
    
    (ok proof-id)
  )
)

(define-public (record-checkpoint
  (proof-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (geohash (optional (string-ascii 16)))
  (scan-method uint)
  (proof-hash (buff 32))
  (notes (optional (string-ascii 256)))
)
  (begin
    (asserts! (is-none (map-get? delivery-proofs { proof-id: proof-id })) ERR-PROOF-EXISTS)
    (asserts! (not (is-cargo-delivered cargo-id)) ERR-ALREADY-DELIVERED)
    
    (map-set delivery-proofs
      { proof-id: proof-id }
      {
        cargo-id: cargo-id,
        from-handler: tx-sender,
        to-handler: tx-sender,
        proof-status: PROOF-STATUS-CHECKPOINT,
        timestamp: stacks-block-height,
        geohash: geohash,
        scan-method: scan-method,
        proof-hash: proof-hash,
        signature-hash: none,
        notes: notes,
        created-at: stacks-block-height
      }
    )
    
    (let (
      (event-index (increment-cargo-proof-count cargo-id))
    )
      (map-set cargo-proof-history
        { cargo-id: cargo-id, event-index: event-index }
        { proof-id: proof-id }
      )
    )
    
    (var-set total-proofs (+ (var-get total-proofs) u1))
    (ok proof-id)
  )
)

(define-public (record-final-delivery
  (proof-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (receiver principal)
  (geohash (optional (string-ascii 16)))
  (scan-method uint)
  (proof-hash (buff 32))
  (receiver-signature (buff 32))
  (condition-notes (string-ascii 256))
)
  (begin
    (asserts! (is-none (map-get? delivery-proofs { proof-id: proof-id })) ERR-PROOF-EXISTS)
    (asserts! (not (is-cargo-delivered cargo-id)) ERR-ALREADY-DELIVERED)
    
    ;; Create delivery proof
    (map-set delivery-proofs
      { proof-id: proof-id }
      {
        cargo-id: cargo-id,
        from-handler: tx-sender,
        to-handler: receiver,
        proof-status: PROOF-STATUS-DELIVERED,
        timestamp: stacks-block-height,
        geohash: geohash,
        scan-method: scan-method,
        proof-hash: proof-hash,
        signature-hash: (some receiver-signature),
        notes: (some condition-notes),
        created-at: stacks-block-height
      }
    )
    
    ;; Record final delivery
    (map-set final-delivery-proof
      { cargo-id: cargo-id }
      {
        proof-id: proof-id,
        delivered-at: stacks-block-height,
        receiver-signature: receiver-signature,
        condition-notes: condition-notes
      }
    )
    
    ;; Add to history
    (let (
      (event-index (increment-cargo-proof-count cargo-id))
    )
      (map-set cargo-proof-history
        { cargo-id: cargo-id, event-index: event-index }
        { proof-id: proof-id }
      )
    )
    
    ;; Update reputation
    (update-handler-reputation tx-sender true false)
    (var-set total-proofs (+ (var-get total-proofs) u1))
    
    (ok proof-id)
  )
)

(define-public (record-exception
  (proof-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (exception-reason (string-ascii 256))
  (proof-hash (buff 32))
)
  (begin
    (asserts! (is-none (map-get? delivery-proofs { proof-id: proof-id })) ERR-PROOF-EXISTS)
    
    (map-set delivery-proofs
      { proof-id: proof-id }
      {
        cargo-id: cargo-id,
        from-handler: tx-sender,
        to-handler: tx-sender,
        proof-status: PROOF-STATUS-EXCEPTION,
        timestamp: stacks-block-height,
        geohash: none,
        scan-method: SCAN-METHOD-MANUAL,
        proof-hash: proof-hash,
        signature-hash: none,
        notes: (some exception-reason),
        created-at: stacks-block-height
      }
    )
    
    (let (
      (event-index (increment-cargo-proof-count cargo-id))
    )
      (map-set cargo-proof-history
        { cargo-id: cargo-id, event-index: event-index }
        { proof-id: proof-id }
      )
    )
    
    (update-handler-reputation tx-sender false true)
    (var-set total-proofs (+ (var-get total-proofs) u1))
    
    (ok proof-id)
  )
)

(define-public (set-handover-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set handover-fee new-fee)
    (ok true)
  )
)

;; title: delivery-proof
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

