;; iot-gps-oracle.clar
;; Anchors hashed IoT telemetry (GPS pings, temperature, shock sensors) and verifier attestations
;; Associates telemetry windows with cargo IDs

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-TELEMETRY-EXISTS (err u401))
(define-constant ERR-TELEMETRY-NOT-FOUND (err u402))
(define-constant ERR-INVALID-WINDOW (err u403))
(define-constant ERR-NOT-VERIFIED (err u404))
(define-constant ERR-VERIFIER-NOT-ALLOWLISTED (err u405))
(define-constant ERR-INVALID-SENSOR-DATA (err u406))

;; Telemetry types
(define-constant TELEMETRY-GPS u1)
(define-constant TELEMETRY-TEMPERATURE u2)
(define-constant TELEMETRY-SHOCK u3)
(define-constant TELEMETRY-HUMIDITY u4)
(define-constant TELEMETRY-DOOR u5)

;; Data maps
(define-map telemetry-windows
  { telemetry-id: (string-ascii 64) }
  {
    cargo-id: (string-ascii 64),
    route-leg-id: (optional (string-ascii 32)),
    window-start: uint,
    window-end: uint,
    telemetry-type: uint,
    geo-bounds-hash: (optional (buff 32)),
    sensor-data-hash: (buff 32),
    verifier: (optional principal),
    verifier-sig-hash: (optional (buff 32)),
    is-verified: bool,
    deviation-flagged: bool,
    created-at: uint
  }
)

(define-map cargo-telemetry-index
  { cargo-id: (string-ascii 64), telemetry-index: uint }
  { telemetry-id: (string-ascii 64) }
)

(define-map cargo-telemetry-count
  { cargo-id: (string-ascii 64) }
  { count: uint }
)

(define-map telemetry-deviations
  { telemetry-id: (string-ascii 64) }
  {
    deviation-type: (string-ascii 64),
    severity: uint,
    threshold-breached: (string-ascii 128),
    detected-at: uint,
    auto-flagged: bool
  }
)

(define-map verifier-allowlist
  { verifier: principal }
  {
    is-active: bool,
    total-verifications: uint,
    reputation-score: uint,
    added-at: uint
  }
)

(define-map sensor-thresholds
  { sensor-type: uint }
  {
    min-value: int,
    max-value: int,
    warning-threshold: int,
    critical-threshold: int
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var total-telemetry-windows uint u0)
(define-data-var total-deviations uint u0)
(define-data-var verification-required bool false)

;; Authorization
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

(define-read-only (is-verifier-allowlisted (verifier principal))
  (match (map-get? verifier-allowlist { verifier: verifier })
    entry (get is-active entry)
    false
  )
)

;; Read-only functions
(define-read-only (get-telemetry-window (telemetry-id (string-ascii 64)))
  (map-get? telemetry-windows { telemetry-id: telemetry-id })
)

(define-read-only (get-cargo-telemetry-at-index (cargo-id (string-ascii 64)) (telemetry-index uint))
  (match (map-get? cargo-telemetry-index { cargo-id: cargo-id, telemetry-index: telemetry-index })
    index-entry (map-get? telemetry-windows { telemetry-id: (get telemetry-id index-entry) })
    none
  )
)

(define-read-only (get-cargo-telemetry-count (cargo-id (string-ascii 64)))
  (default-to { count: u0 } (map-get? cargo-telemetry-count { cargo-id: cargo-id }))
)

(define-read-only (get-deviation (telemetry-id (string-ascii 64)))
  (map-get? telemetry-deviations { telemetry-id: telemetry-id })
)

(define-read-only (get-verifier-info (verifier principal))
  (map-get? verifier-allowlist { verifier: verifier })
)

(define-read-only (get-sensor-threshold (sensor-type uint))
  (map-get? sensor-thresholds { sensor-type: sensor-type })
)

(define-read-only (get-total-telemetry-windows)
  (var-get total-telemetry-windows)
)

(define-read-only (get-total-deviations)
  (var-get total-deviations)
)

;; Private helpers
(define-private (increment-cargo-telemetry-count (cargo-id (string-ascii 64)))
  (let (
    (current-count (get count (get-cargo-telemetry-count cargo-id)))
  )
    (map-set cargo-telemetry-count
      { cargo-id: cargo-id }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

(define-private (increment-verifier-count (verifier principal))
  (match (map-get? verifier-allowlist { verifier: verifier })
    entry
      (map-set verifier-allowlist
        { verifier: verifier }
        (merge entry { total-verifications: (+ (get total-verifications entry) u1) })
      )
    false
  )
)

;; Public functions
(define-public (anchor-telemetry-window
  (telemetry-id (string-ascii 64))
  (cargo-id (string-ascii 64))
  (route-leg-id (optional (string-ascii 32)))
  (window-start uint)
  (window-end uint)
  (telemetry-type uint)
  (geo-bounds-hash (optional (buff 32)))
  (sensor-data-hash (buff 32))
)
  (begin
    (asserts! (is-none (map-get? telemetry-windows { telemetry-id: telemetry-id })) ERR-TELEMETRY-EXISTS)
    (asserts! (< window-start window-end) ERR-INVALID-WINDOW)
    (asserts! (<= telemetry-type TELEMETRY-DOOR) ERR-INVALID-SENSOR-DATA)
    
    ;; Create telemetry record
    (map-set telemetry-windows
      { telemetry-id: telemetry-id }
      {
        cargo-id: cargo-id,
        route-leg-id: route-leg-id,
        window-start: window-start,
        window-end: window-end,
        telemetry-type: telemetry-type,
        geo-bounds-hash: geo-bounds-hash,
        sensor-data-hash: sensor-data-hash,
        verifier: none,
        verifier-sig-hash: none,
        is-verified: false,
        deviation-flagged: false,
        created-at: stacks-block-height
      }
    )
    
    ;; Add to cargo index
    (let (
      (telemetry-index (increment-cargo-telemetry-count cargo-id))
    )
      (map-set cargo-telemetry-index
        { cargo-id: cargo-id, telemetry-index: telemetry-index }
        { telemetry-id: telemetry-id }
      )
    )
    
    (var-set total-telemetry-windows (+ (var-get total-telemetry-windows) u1))
    (ok telemetry-id)
  )
)

(define-public (add-verifier-attestation
  (telemetry-id (string-ascii 64))
  (verifier-sig-hash (buff 32))
)
  (let (
    (telemetry (unwrap! (get-telemetry-window telemetry-id) ERR-TELEMETRY-NOT-FOUND))
  )
    (asserts! (is-verifier-allowlisted tx-sender) ERR-VERIFIER-NOT-ALLOWLISTED)
    
    (map-set telemetry-windows
      { telemetry-id: telemetry-id }
      (merge telemetry {
        verifier: (some tx-sender),
        verifier-sig-hash: (some verifier-sig-hash),
        is-verified: true
      })
    )
    
    (increment-verifier-count tx-sender)
    (ok true)
  )
)

(define-public (flag-deviation
  (telemetry-id (string-ascii 64))
  (deviation-type (string-ascii 64))
  (severity uint)
  (threshold-breached (string-ascii 128))
  (auto-flagged bool)
)
  (let (
    (telemetry (unwrap! (get-telemetry-window telemetry-id) ERR-TELEMETRY-NOT-FOUND))
  )
    (asserts! (or (is-contract-owner) (is-verifier-allowlisted tx-sender)) ERR-NOT-AUTHORIZED)
    
    ;; Mark telemetry as having deviation
    (map-set telemetry-windows
      { telemetry-id: telemetry-id }
      (merge telemetry { deviation-flagged: true })
    )
    
    ;; Record deviation details
    (map-set telemetry-deviations
      { telemetry-id: telemetry-id }
      {
        deviation-type: deviation-type,
        severity: severity,
        threshold-breached: threshold-breached,
        detected-at: stacks-block-height,
        auto-flagged: auto-flagged
      }
    )
    
    (var-set total-deviations (+ (var-get total-deviations) u1))
    (ok true)
  )
)

(define-public (add-verifier-to-allowlist (verifier principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set verifier-allowlist
      { verifier: verifier }
      {
        is-active: true,
        total-verifications: u0,
        reputation-score: u100,
        added-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

(define-public (remove-verifier-from-allowlist (verifier principal))
  (let (
    (verifier-info (unwrap! (get-verifier-info verifier) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set verifier-allowlist
      { verifier: verifier }
      (merge verifier-info { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (set-sensor-threshold
  (sensor-type uint)
  (min-value int)
  (max-value int)
  (warning-threshold int)
  (critical-threshold int)
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set sensor-thresholds
      { sensor-type: sensor-type }
      {
        min-value: min-value,
        max-value: max-value,
        warning-threshold: warning-threshold,
        critical-threshold: critical-threshold
      }
    )
    
    (ok true)
  )
)

(define-public (set-verification-required (required bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set verification-required required)
    (ok true)
  )
)

;; title: iot-gps-oracle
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

