;; cargo-ledger.clar
;; Registers cargo units and planned routes with hashed manifests, custody owner, and compliance tags
;; Supports batch containers and item-level linkage

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CARGO-EXISTS (err u101))
(define-constant ERR-CARGO-NOT-FOUND (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-ROUTE-LOCKED (err u104))
(define-constant ERR-INVALID-PARENT (err u105))
(define-constant ERR-INVALID-INPUT (err u106))

;; Cargo status constants
(define-constant STATUS-REGISTERED u0)
(define-constant STATUS-IN-TRANSIT u1)
(define-constant STATUS-DELIVERED u2)
(define-constant STATUS-EXCEPTION u3)

;; Data maps
(define-map cargo-registry
  { cargo-id: (string-ascii 64) }
  {
    owner: principal,
    shipper: principal,
    receiver: principal,
    parent-container: (optional (string-ascii 64)),
    status: uint,
    route-hash: (buff 32),
    manifest-hash: (buff 32),
    compliance-tags: (list 10 (string-ascii 32)),
    created-at: uint,
    route-locked: bool,
    route-legs: uint
  }
)

(define-map cargo-metadata
  { cargo-id: (string-ascii 64) }
  {
    cargo-type: (string-ascii 32),
    weight-kg: uint,
    volume-m3: uint,
    value-usd: uint,
    special-handling: (list 5 (string-ascii 32))
  }
)

(define-map container-children
  { container-id: (string-ascii 64), child-index: uint }
  { child-id: (string-ascii 64) }
)

(define-map cargo-stats
  { owner: principal }
  {
    total-registered: uint,
    total-in-transit: uint,
    total-delivered: uint
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var total-cargo-count uint u0)
(define-data-var registration-fee uint u1000000) ;; 1 STX in microSTX

;; Authorization helpers
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

(define-read-only (is-cargo-owner (cargo-id (string-ascii 64)))
  (match (map-get? cargo-registry { cargo-id: cargo-id })
    cargo (is-eq tx-sender (get owner cargo))
    false
  )
)

;; Read-only functions
(define-read-only (get-cargo-info (cargo-id (string-ascii 64)))
  (map-get? cargo-registry { cargo-id: cargo-id })
)

(define-read-only (get-cargo-metadata (cargo-id (string-ascii 64)))
  (map-get? cargo-metadata { cargo-id: cargo-id })
)

(define-read-only (get-container-child (container-id (string-ascii 64)) (child-index uint))
  (map-get? container-children { container-id: container-id, child-index: child-index })
)

(define-read-only (get-owner-stats (owner principal))
  (default-to 
    { total-registered: u0, total-in-transit: u0, total-delivered: u0 }
    (map-get? cargo-stats { owner: owner })
  )
)

(define-read-only (get-total-cargo-count)
  (var-get total-cargo-count)
)

(define-read-only (get-registration-fee)
  (var-get registration-fee)
)

;; Private helper functions
(define-private (increment-owner-stats (owner principal) (status uint))
  (let (
    (current-stats (get-owner-stats owner))
  )
    (map-set cargo-stats
      { owner: owner }
      (merge current-stats { total-registered: (+ (get total-registered current-stats) u1) })
    )
  )
)

(define-private (update-status-stats (owner principal) (old-status uint) (new-status uint))
  (let (
    (current-stats (get-owner-stats owner))
  )
    (if (is-eq new-status STATUS-IN-TRANSIT)
      (map-set cargo-stats { owner: owner }
        (merge current-stats { total-in-transit: (+ (get total-in-transit current-stats) u1) })
      )
      (if (is-eq new-status STATUS-DELIVERED)
        (map-set cargo-stats { owner: owner }
          (merge current-stats { 
            total-in-transit: (- (get total-in-transit current-stats) u1),
            total-delivered: (+ (get total-delivered current-stats) u1) 
          })
        )
        true
      )
    )
  )
)

;; Public functions
(define-public (register-cargo 
  (cargo-id (string-ascii 64))
  (shipper principal)
  (receiver principal)
  (parent-container (optional (string-ascii 64)))
  (route-hash (buff 32))
  (manifest-hash (buff 32))
  (compliance-tags (list 10 (string-ascii 32)))
  (route-legs uint)
)
  (begin
    (asserts! (> (len cargo-id) u0) ERR-INVALID-INPUT)
    (asserts! (is-none (map-get? cargo-registry { cargo-id: cargo-id })) ERR-CARGO-EXISTS)
    (asserts! (> route-legs u0) ERR-INVALID-INPUT)
    
    ;; Validate parent container exists if specified
    (match parent-container
      parent-id (asserts! (is-some (map-get? cargo-registry { cargo-id: parent-id })) ERR-INVALID-PARENT)
      true
    )
    
    ;; Register cargo
    (map-set cargo-registry
      { cargo-id: cargo-id }
      {
        owner: tx-sender,
        shipper: shipper,
        receiver: receiver,
        parent-container: parent-container,
        status: STATUS-REGISTERED,
        route-hash: route-hash,
        manifest-hash: manifest-hash,
        compliance-tags: compliance-tags,
        created-at: stacks-block-height,
        route-locked: false,
        route-legs: route-legs
      }
    )
    
    ;; Update stats
    (increment-owner-stats tx-sender STATUS-REGISTERED)
    (var-set total-cargo-count (+ (var-get total-cargo-count) u1))
    
    (ok cargo-id)
  )
)

(define-public (set-cargo-metadata
  (cargo-id (string-ascii 64))
  (cargo-type (string-ascii 32))
  (weight-kg uint)
  (volume-m3 uint)
  (value-usd uint)
  (special-handling (list 5 (string-ascii 32)))
)
  (begin
    (asserts! (is-cargo-owner cargo-id) ERR-NOT-AUTHORIZED)
    
    (map-set cargo-metadata
      { cargo-id: cargo-id }
      {
        cargo-type: cargo-type,
        weight-kg: weight-kg,
        volume-m3: volume-m3,
        value-usd: value-usd,
        special-handling: special-handling
      }
    )
    
    (ok true)
  )
)

(define-public (add-container-child
  (container-id (string-ascii 64))
  (child-id (string-ascii 64))
  (child-index uint)
)
  (begin
    (asserts! (is-cargo-owner container-id) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? cargo-registry { cargo-id: child-id })) ERR-CARGO-NOT-FOUND)
    
    (map-set container-children
      { container-id: container-id, child-index: child-index }
      { child-id: child-id }
    )
    
    (ok true)
  )
)

(define-public (update-cargo-status
  (cargo-id (string-ascii 64))
  (new-status uint)
)
  (let (
    (cargo (unwrap! (map-get? cargo-registry { cargo-id: cargo-id }) ERR-CARGO-NOT-FOUND))
  )
    (asserts! (is-cargo-owner cargo-id) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-EXCEPTION) ERR-INVALID-STATUS)
    
    (map-set cargo-registry
      { cargo-id: cargo-id }
      (merge cargo { status: new-status })
    )
    
    (update-status-stats (get owner cargo) (get status cargo) new-status)
    
    (ok true)
  )
)

(define-public (lock-route (cargo-id (string-ascii 64)))
  (let (
    (cargo (unwrap! (map-get? cargo-registry { cargo-id: cargo-id }) ERR-CARGO-NOT-FOUND))
  )
    (asserts! (is-cargo-owner cargo-id) ERR-NOT-AUTHORIZED)
    (asserts! (not (get route-locked cargo)) ERR-ROUTE-LOCKED)
    
    (map-set cargo-registry
      { cargo-id: cargo-id }
      (merge cargo { route-locked: true })
    )
    
    (ok true)
  )
)

(define-public (set-registration-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set registration-fee new-fee)
    (ok true)
  )
)

(define-public (transfer-ownership (cargo-id (string-ascii 64)) (new-owner principal))
  (let (
    (cargo (unwrap! (map-get? cargo-registry { cargo-id: cargo-id }) ERR-CARGO-NOT-FOUND))
  )
    (asserts! (is-cargo-owner cargo-id) ERR-NOT-AUTHORIZED)
    
    (map-set cargo-registry
      { cargo-id: cargo-id }
      (merge cargo { owner: new-owner })
    )
    
    (ok true)
  )
)

;; title: cargo-ledger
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

