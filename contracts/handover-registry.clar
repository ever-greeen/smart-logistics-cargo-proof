;; handover-registry.clar
;; Append-only chain of custody that links each scan to previous state
;; Prevents replays and double handovers; exposes verifiable timelines

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-EVENT-EXISTS (err u301))
(define-constant ERR-EVENT-NOT-FOUND (err u302))
(define-constant ERR-INVALID-PREV-EVENT (err u303))
(define-constant ERR-CHAIN-BROKEN (err u304))
(define-constant ERR-REPLAY-DETECTED (err u305))
(define-constant ERR-INVALID-NONCE (err u306))

;; Data maps
(define-map handover-events
  { event-id: (string-ascii 64) }
  {
    cargo-id: (string-ascii 64),
    prev-event-id: (optional (string-ascii 64)),
    handler-from: principal,
    handler-to: principal,
    event-type: (string-ascii 32),
    timestamp: uint,
    geohash: (optional (string-ascii 16)),
    nonce: uint,
    event-hash: (buff 32),
    verified: bool,
    stacks-block-height: uint
  }
)

(define-map cargo-chain-head
  { cargo-id: (string-ascii 64) }
  {
    latest-event-id: (string-ascii 64),
    event-count: uint,
    chain-root: (buff 32),
    last-updated: uint
  }
)

(define-map event-nonces
  { cargo-id: (string-ascii 64), nonce: uint }
  { used: bool }
)

(define-map handler-event-count
  { handler: principal }
  { total-events: uint }
)

(define-map timeline-checkpoints
  { cargo-id: (string-ascii 64), checkpoint-index: uint }
  {
    event-id: (string-ascii 64),
    cumulative-hash: (buff 32),
    event-count: uint
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var total-events uint u0)
(define-data-var checkpoint-interval uint u10)

;; Authorization
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

;; Read-only functions
(define-read-only (get-event (event-id (string-ascii 64)))
  (map-get? handover-events { event-id: event-id })
)

(define-read-only (get-cargo-chain-head (cargo-id (string-ascii 64)))
  (map-get? cargo-chain-head { cargo-id: cargo-id })
)

(define-read-only (is-nonce-used (cargo-id (string-ascii 64)) (nonce uint))
  (match (map-get? event-nonces { cargo-id: cargo-id, nonce: nonce })
    entry (get used entry)
    false
  )
)

(define-read-only (get-handler-event-count (handler principal))
  (default-to { total-events: u0 } 
    (map-get? handler-event-count { handler: handler })
  )
)

(define-read-only (get-timeline-checkpoint (cargo-id (string-ascii 64)) (checkpoint-index uint))
  (map-get? timeline-checkpoints { cargo-id: cargo-id, checkpoint-index: checkpoint-index })
)

(define-read-only (get-total-events)
  (var-get total-events)
)

(define-read-only (verify-chain-integrity (cargo-id (string-ascii 64)) (event-id (string-ascii 64)))
  (match (get-event event-id)
    event 
      (match (get prev-event-id event)
        prev-id
          (match (get-event prev-id)
            prev-event (ok true)
            (err "Previous event not found")
          )
        (ok true) ;; First event, no previous
      )
    (err "Event not found")
  )
)

;; Private helpers
(define-private (increment-handler-count (handler principal))
  (let (
    (current-count (get total-events (get-handler-event-count handler)))
  )
    (map-set handler-event-count
      { handler: handler }
      { total-events: (+ current-count u1) }
    )
  )
)

(define-private (compute-chain-hash (event-hash (buff 32)) (prev-hash (buff 32)))
  (sha256 (concat event-hash prev-hash))
)

(define-private (should-create-checkpoint (event-count uint))
  (is-eq (mod event-count (var-get checkpoint-interval)) u0)
)

;; Public functions
(define-public (register-handover-event
  (event-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (prev-event-id (optional (string-ascii 64)))
  (handler-to principal)
  (event-type (string-ascii 32))
  (geohash (optional (string-ascii 16)))
  (nonce uint)
  (event-hash (buff 32))
)
  (begin
    (asserts! (is-none (map-get? handover-events { event-id: event-id })) ERR-EVENT-EXISTS)
    (asserts! (not (is-nonce-used cargo-id nonce)) ERR-REPLAY-DETECTED)
    
    ;; Verify previous event if specified
    (match prev-event-id
      prev-id
        (begin
          (asserts! (is-some (get-event prev-id)) ERR-INVALID-PREV-EVENT)
          (let (
            (chain-head (unwrap! (get-cargo-chain-head cargo-id) ERR-CHAIN-BROKEN))
          )
            (asserts! (is-eq (get latest-event-id chain-head) prev-id) ERR-CHAIN-BROKEN)
          )
        )
      true ;; First event for this cargo
    )
    
    ;; Create event record
    (map-set handover-events
      { event-id: event-id }
      {
        cargo-id: cargo-id,
        prev-event-id: prev-event-id,
        handler-from: tx-sender,
        handler-to: handler-to,
        event-type: event-type,
        timestamp: stacks-block-height,
        geohash: geohash,
        nonce: nonce,
        event-hash: event-hash,
        verified: true,
        stacks-block-height: stacks-block-height
      }
    )
    
    ;; Mark nonce as used
    (map-set event-nonces
      { cargo-id: cargo-id, nonce: nonce }
      { used: true }
    )
    
    ;; Update chain head
    (let (
      (current-head (get-cargo-chain-head cargo-id))
      (new-event-count (match current-head
        head (+ (get event-count head) u1)
        u1
      ))
      (prev-chain-root (match current-head
        head (get chain-root head)
        0x0000000000000000000000000000000000000000000000000000000000000000
      ))
      (new-chain-root (compute-chain-hash event-hash prev-chain-root))
    )
      (map-set cargo-chain-head
        { cargo-id: cargo-id }
        {
          latest-event-id: event-id,
          event-count: new-event-count,
          chain-root: new-chain-root,
          last-updated: stacks-block-height
        }
      )
      
      ;; Create checkpoint if needed
      (if (should-create-checkpoint new-event-count)
        (map-set timeline-checkpoints
          { cargo-id: cargo-id, checkpoint-index: (/ new-event-count (var-get checkpoint-interval)) }
          {
            event-id: event-id,
            cumulative-hash: new-chain-root,
            event-count: new-event-count
          }
        )
        true
      )
    )
    
    ;; Update stats
    (increment-handler-count tx-sender)
    (var-set total-events (+ (var-get total-events) u1))
    
    (ok event-id)
  )
)

(define-public (verify-event-chain
  (cargo-id (string-ascii 64))
  (event-ids (list 50 (string-ascii 64)))
)
  (let (
    (chain-head (unwrap! (get-cargo-chain-head cargo-id) ERR-EVENT-NOT-FOUND))
  )
    (ok (get chain-root chain-head))
  )
)

(define-public (mark-event-verified
  (event-id (string-ascii 64))
)
  (let (
    (event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set handover-events
      { event-id: event-id }
      (merge event { verified: true })
    )
    
    (ok true)
  )
)

(define-public (get-cargo-timeline
  (cargo-id (string-ascii 64))
  (start-index uint)
  (limit uint)
)
  (let (
    (chain-head (unwrap! (get-cargo-chain-head cargo-id) ERR-EVENT-NOT-FOUND))
  )
    (ok {
      total-events: (get event-count chain-head),
      latest-event: (get latest-event-id chain-head),
      chain-root: (get chain-root chain-head),
      last-updated: (get last-updated chain-head)
    })
  )
)

(define-public (set-checkpoint-interval (new-interval uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> new-interval u0) ERR-INVALID-NONCE)
    (var-set checkpoint-interval new-interval)
    (ok true)
  )
)

(define-public (compute-timeline-proof
  (cargo-id (string-ascii 64))
)
  (let (
    (chain-head (unwrap! (get-cargo-chain-head cargo-id) ERR-EVENT-NOT-FOUND))
  )
    (ok {
      chain-root: (get chain-root chain-head),
      event-count: (get event-count chain-head),
      timestamp: (get last-updated chain-head)
    })
  )
)

;; title: handover-registry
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

