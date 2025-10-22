;; registry-index.clar
;; Queryable views by cargo ID, container, route leg, handler, and status
;; Supports pagination and compliance exports

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INDEX-NOT-FOUND (err u501))
(define-constant ERR-INVALID-PARAMS (err u502))
(define-constant ERR-INVALID-STATUS (err u503))

;; Status constants
(define-constant STATUS-REGISTERED u0)
(define-constant STATUS-IN-TRANSIT u1)
(define-constant STATUS-DELIVERED u2)
(define-constant STATUS-EXCEPTION u3)

;; Data maps
(define-map cargo-by-status
  { status: uint, index: uint }
  { cargo-id: (string-ascii 64) }
)

(define-map status-cargo-count
  { status: uint }
  { count: uint }
)

(define-map cargo-by-handler
  { handler: principal, index: uint }
  { cargo-id: (string-ascii 64) }
)

(define-map handler-cargo-count
  { handler: principal }
  { count: uint }
)

(define-map cargo-by-container
  { container-id: (string-ascii 64), index: uint }
  { cargo-id: (string-ascii 64) }
)

(define-map container-cargo-count
  { container-id: (string-ascii 64) }
  { count: uint }
)

(define-map cargo-by-route-leg
  { route-leg: (string-ascii 64), index: uint }
  { cargo-id: (string-ascii 64) }
)

(define-map route-leg-cargo-count
  { route-leg: (string-ascii 64) }
  { count: uint }
)

(define-map cargo-metadata-index
  { cargo-id: (string-ascii 64) }
  {
    last-handler: (optional principal),
    last-location: (optional (string-ascii 16)),
    last-updated: uint,
    total-handovers: uint,
    has-exceptions: bool,
    is-delivered: bool
  }
)

(define-map time-period-stats
  { period-start: uint, period-end: uint }
  {
    total-registered: uint,
    total-delivered: uint,
    total-exceptions: uint,
    avg-transit-time: uint
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var indexing-enabled bool true)

;; Authorization
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

;; Read-only functions
(define-read-only (get-cargo-by-status (status uint) (index uint))
  (map-get? cargo-by-status { status: status, index: index })
)

(define-read-only (get-status-cargo-count (status uint))
  (default-to { count: u0 } (map-get? status-cargo-count { status: status }))
)

(define-read-only (get-cargo-by-handler (handler principal) (index uint))
  (map-get? cargo-by-handler { handler: handler, index: index })
)

(define-read-only (get-handler-cargo-count (handler principal))
  (default-to { count: u0 } (map-get? handler-cargo-count { handler: handler }))
)

(define-read-only (get-cargo-by-container (container-id (string-ascii 64)) (index uint))
  (map-get? cargo-by-container { container-id: container-id, index: index })
)

(define-read-only (get-container-cargo-count (container-id (string-ascii 64)))
  (default-to { count: u0 } (map-get? container-cargo-count { container-id: container-id }))
)

(define-read-only (get-cargo-by-route-leg (route-leg (string-ascii 64)) (index uint))
  (map-get? cargo-by-route-leg { route-leg: route-leg, index: index })
)

(define-read-only (get-route-leg-cargo-count (route-leg (string-ascii 64)))
  (default-to { count: u0 } (map-get? route-leg-cargo-count { route-leg: route-leg }))
)

(define-read-only (get-cargo-metadata (cargo-id (string-ascii 64)))
  (map-get? cargo-metadata-index { cargo-id: cargo-id })
)

(define-read-only (get-period-stats (period-start uint) (period-end uint))
  (map-get? time-period-stats { period-start: period-start, period-end: period-end })
)

(define-read-only (query-cargo-list 
  (status uint)
  (start-index uint)
  (limit uint)
)
  (let (
    (total-count (get count (get-status-cargo-count status)))
  )
    (ok {
      total: total-count,
      start: start-index,
      limit: limit
    })
  )
)

;; Private helpers
(define-private (increment-status-count (status uint))
  (let (
    (current-count (get count (get-status-cargo-count status)))
  )
    (map-set status-cargo-count
      { status: status }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

(define-private (increment-handler-count (handler principal))
  (let (
    (current-count (get count (get-handler-cargo-count handler)))
  )
    (map-set handler-cargo-count
      { handler: handler }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

(define-private (increment-container-count (container-id (string-ascii 64)))
  (let (
    (current-count (get count (get-container-cargo-count container-id)))
  )
    (map-set container-cargo-count
      { container-id: container-id }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

(define-private (increment-route-leg-count (route-leg (string-ascii 64)))
  (let (
    (current-count (get count (get-route-leg-cargo-count route-leg)))
  )
    (map-set route-leg-cargo-count
      { route-leg: route-leg }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

;; Public functions
(define-public (index-cargo-by-status
  (cargo-id (string-ascii 64))
  (status uint)
)
  (begin
    (asserts! (var-get indexing-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (<= status STATUS-EXCEPTION) ERR-INVALID-STATUS)
    
    (let (
      (index (increment-status-count status))
    )
      (map-set cargo-by-status
        { status: status, index: index }
        { cargo-id: cargo-id }
      )
    )
    
    (ok true)
  )
)

(define-public (index-cargo-by-handler
  (cargo-id (string-ascii 64))
  (handler principal)
)
  (begin
    (asserts! (var-get indexing-enabled) ERR-NOT-AUTHORIZED)
    
    (let (
      (index (increment-handler-count handler))
    )
      (map-set cargo-by-handler
        { handler: handler, index: index }
        { cargo-id: cargo-id }
      )
    )
    
    (ok true)
  )
)

(define-public (index-cargo-by-container
  (cargo-id (string-ascii 64))
  (container-id (string-ascii 64))
)
  (begin
    (asserts! (var-get indexing-enabled) ERR-NOT-AUTHORIZED)
    
    (let (
      (index (increment-container-count container-id))
    )
      (map-set cargo-by-container
        { container-id: container-id, index: index }
        { cargo-id: cargo-id }
      )
    )
    
    (ok true)
  )
)

(define-public (index-cargo-by-route-leg
  (cargo-id (string-ascii 64))
  (route-leg (string-ascii 64))
)
  (begin
    (asserts! (var-get indexing-enabled) ERR-NOT-AUTHORIZED)
    
    (let (
      (index (increment-route-leg-count route-leg))
    )
      (map-set cargo-by-route-leg
        { route-leg: route-leg, index: index }
        { cargo-id: cargo-id }
      )
    )
    
    (ok true)
  )
)

(define-public (update-cargo-metadata
  (cargo-id (string-ascii 64))
  (last-handler (optional principal))
  (last-location (optional (string-ascii 16)))
  (total-handovers uint)
  (has-exceptions bool)
  (is-delivered bool)
)
  (begin
    (asserts! (var-get indexing-enabled) ERR-NOT-AUTHORIZED)
    
    (map-set cargo-metadata-index
      { cargo-id: cargo-id }
      {
        last-handler: last-handler,
        last-location: last-location,
        last-updated: stacks-block-height,
        total-handovers: total-handovers,
        has-exceptions: has-exceptions,
        is-delivered: is-delivered
      }
    )
    
    (ok true)
  )
)

(define-public (record-period-stats
  (period-start uint)
  (period-end uint)
  (total-registered uint)
  (total-delivered uint)
  (total-exceptions uint)
  (avg-transit-time uint)
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (< period-start period-end) ERR-INVALID-PARAMS)
    
    (map-set time-period-stats
      { period-start: period-start, period-end: period-end }
      {
        total-registered: total-registered,
        total-delivered: total-delivered,
        total-exceptions: total-exceptions,
        avg-transit-time: avg-transit-time
      }
    )
    
    (ok true)
  )
)

(define-public (set-indexing-enabled (enabled bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set indexing-enabled enabled)
    (ok true)
  )
)

;; title: registry-index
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

