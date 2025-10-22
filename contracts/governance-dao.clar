;; governance-dao.clar
;; Manages allowlists (handlers/scanners/oracle verifiers), route policy rules, SLA thresholds, and disclosure levels
;; Implements proposals and voting for decentralized governance

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u600))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u601))
(define-constant ERR-PROPOSAL-EXPIRED (err u602))
(define-constant ERR-ALREADY-VOTED (err u603))
(define-constant ERR-PROPOSAL-NOT-ACTIVE (err u604))
(define-constant ERR-INSUFFICIENT-STAKE (err u605))
(define-constant ERR-INVALID-THRESHOLD (err u606))
(define-constant ERR-MEMBER-NOT-FOUND (err u607))

;; Role types
(define-constant ROLE-HANDLER u1)
(define-constant ROLE-SCANNER u2)
(define-constant ROLE-ORACLE-VERIFIER u3)
(define-constant ROLE-AUDITOR u4)
(define-constant ROLE-ADMIN u5)

;; Proposal types
(define-constant PROPOSAL-ADD-MEMBER u1)
(define-constant PROPOSAL-REMOVE-MEMBER u2)
(define-constant PROPOSAL-UPDATE-POLICY u3)
(define-constant PROPOSAL-UPDATE-SLA u4)
(define-constant PROPOSAL-UPDATE-FEE u5)

;; Proposal status
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-PASSED u2)
(define-constant STATUS-REJECTED u3)
(define-constant STATUS-EXECUTED u4)

;; Data maps
(define-map members
  { member: principal }
  {
    roles: (list 5 uint),
    stake-amount: uint,
    voting-power: uint,
    joined-at: uint,
    is-active: bool,
    reputation-score: uint
  }
)

(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    proposal-type: uint,
    title: (string-ascii 128),
    description: (string-ascii 512),
    target: (optional principal),
    new-value: (optional uint),
    votes-for: uint,
    votes-against: uint,
    status: uint,
    created-at: uint,
    expires-at: uint,
    executed-at: (optional uint)
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voting-power: uint, voted-at: uint }
)

(define-map role-allowlists
  { role: uint, member: principal }
  { is-allowed: bool, granted-at: uint }
)

(define-map route-policies
  { policy-id: (string-ascii 64) }
  {
    policy-name: (string-ascii 128),
    max-transit-time: uint,
    required-checkpoints: uint,
    geo-corridor-hash: (buff 32),
    is-active: bool
  }
)

(define-map sla-thresholds
  { threshold-type: (string-ascii 32) }
  {
    min-value: int,
    max-value: int,
    penalty-amount: uint,
    is-enforced: bool
  }
)

(define-map fee-schedule
  { fee-type: (string-ascii 32) }
  { amount: uint, last-updated: uint }
)

(define-map disclosure-rules
  { cargo-type: (string-ascii 32) }
  {
    public-tracking: bool,
    requires-authorization: bool,
    retention-period: uint
  }
)

;; Data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var proposal-counter uint u0)
(define-data-var total-members uint u0)
(define-data-var voting-period uint u1440) ;; ~10 days in blocks
(define-data-var quorum-percentage uint u51) ;; 51%
(define-data-var min-stake-amount uint u1000000) ;; 1 STX

;; Authorization
(define-read-only (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

(define-read-only (is-member (member principal))
  (match (map-get? members { member: member })
    member-data (get is-active member-data)
    false
  )
)

(define-read-only (has-role (member principal) (role uint))
  (match (map-get? role-allowlists { role: role, member: member })
    entry (get is-allowed entry)
    false
  )
)

;; Read-only functions
(define-read-only (get-member-info (member principal))
  (map-get? members { member: member })
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-route-policy (policy-id (string-ascii 64)))
  (map-get? route-policies { policy-id: policy-id })
)

(define-read-only (get-sla-threshold (threshold-type (string-ascii 32)))
  (map-get? sla-thresholds { threshold-type: threshold-type })
)

(define-read-only (get-fee (fee-type (string-ascii 32)))
  (map-get? fee-schedule { fee-type: fee-type })
)

(define-read-only (get-disclosure-rule (cargo-type (string-ascii 32)))
  (map-get? disclosure-rules { cargo-type: cargo-type })
)

(define-read-only (get-total-members)
  (var-get total-members)
)

(define-read-only (get-voting-period)
  (var-get voting-period)
)

(define-read-only (get-quorum-percentage)
  (var-get quorum-percentage)
)

(define-read-only (calculate-voting-power (stake-amount uint))
  (/ (* stake-amount u100) (var-get min-stake-amount))
)

;; Private helpers
(define-private (is-proposal-active (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal
      (and 
        (is-eq (get status proposal) STATUS-ACTIVE)
        (<= stacks-block-height (get expires-at proposal))
      )
    false
  )
)

(define-private (has-quorum (votes-for uint) (votes-against uint))
  (let (
    (total-votes (+ votes-for votes-against))
    (required-votes (/ (* (var-get total-members) (var-get quorum-percentage)) u100))
  )
    (>= total-votes required-votes)
  )
)

;; Public functions
(define-public (join-dao (stake-amount uint) (roles (list 5 uint)))
  (begin
    (asserts! (>= stake-amount (var-get min-stake-amount)) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? members { member: tx-sender })) ERR-NOT-AUTHORIZED)
    
    (map-set members
      { member: tx-sender }
      {
        roles: roles,
        stake-amount: stake-amount,
        voting-power: (calculate-voting-power stake-amount),
        joined-at: stacks-block-height,
        is-active: true,
        reputation-score: u100
      }
    )
    
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

(define-public (create-proposal
  (proposal-type uint)
  (title (string-ascii 128))
  (description (string-ascii 512))
  (target (optional principal))
  (new-value (optional uint))
)
  (begin
    (asserts! (is-member tx-sender) ERR-NOT-AUTHORIZED)
    
    (let (
      (proposal-id (+ (var-get proposal-counter) u1))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        {
          proposer: tx-sender,
          proposal-type: proposal-type,
          title: title,
          description: description,
          target: target,
          new-value: new-value,
          votes-for: u0,
          votes-against: u0,
          status: STATUS-ACTIVE,
          created-at: stacks-block-height,
          expires-at: (+ stacks-block-height (var-get voting-period)),
          executed-at: none
        }
      )
      
      (var-set proposal-counter proposal-id)
      (ok proposal-id)
    )
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (proposal (unwrap! (get-proposal proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (member-info (unwrap! (get-member-info tx-sender) ERR-NOT-AUTHORIZED))
  )
    (asserts! (is-proposal-active proposal-id) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (is-none (get-vote proposal-id tx-sender)) ERR-ALREADY-VOTED)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { 
        vote: vote-for, 
        voting-power: (get voting-power member-info), 
        voted-at: stacks-block-height 
      }
    )
    
    ;; Update vote counts
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        votes-for: (if vote-for 
          (+ (get votes-for proposal) (get voting-power member-info)) 
          (get votes-for proposal)
        ),
        votes-against: (if (not vote-for) 
          (+ (get votes-against proposal) (get voting-power member-info)) 
          (get votes-against proposal)
        )
      })
    )
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (get-proposal proposal-id) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-member tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (> stacks-block-height (get expires-at proposal)) ERR-PROPOSAL-NOT-ACTIVE)
    
    ;; Check if passed
    (let (
      (passed (and 
        (has-quorum (get votes-for proposal) (get votes-against proposal))
        (> (get votes-for proposal) (get votes-against proposal))
      ))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal {
          status: (if passed STATUS-PASSED STATUS-REJECTED),
          executed-at: (some stacks-block-height)
        })
      )
      
      (ok passed)
    )
  )
)

(define-public (grant-role (member principal) (role uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-member member) ERR-MEMBER-NOT-FOUND)
    
    (map-set role-allowlists
      { role: role, member: member }
      { is-allowed: true, granted-at: stacks-block-height }
    )
    
    (ok true)
  )
)

(define-public (revoke-role (member principal) (role uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set role-allowlists
      { role: role, member: member }
      { is-allowed: false, granted-at: stacks-block-height }
    )
    
    (ok true)
  )
)

(define-public (set-route-policy
  (policy-id (string-ascii 64))
  (policy-name (string-ascii 128))
  (max-transit-time uint)
  (required-checkpoints uint)
  (geo-corridor-hash (buff 32))
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set route-policies
      { policy-id: policy-id }
      {
        policy-name: policy-name,
        max-transit-time: max-transit-time,
        required-checkpoints: required-checkpoints,
        geo-corridor-hash: geo-corridor-hash,
        is-active: true
      }
    )
    
    (ok true)
  )
)

(define-public (set-sla-threshold
  (threshold-type (string-ascii 32))
  (min-value int)
  (max-value int)
  (penalty-amount uint)
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set sla-thresholds
      { threshold-type: threshold-type }
      {
        min-value: min-value,
        max-value: max-value,
        penalty-amount: penalty-amount,
        is-enforced: true
      }
    )
    
    (ok true)
  )
)

(define-public (set-fee (fee-type (string-ascii 32)) (amount uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set fee-schedule
      { fee-type: fee-type }
      { amount: amount, last-updated: stacks-block-height }
    )
    
    (ok true)
  )
)

(define-public (set-disclosure-rule
  (cargo-type (string-ascii 32))
  (public-tracking bool)
  (requires-authorization bool)
  (retention-period uint)
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (map-set disclosure-rules
      { cargo-type: cargo-type }
      {
        public-tracking: public-tracking,
        requires-authorization: requires-authorization,
        retention-period: retention-period
      }
    )
    
    (ok true)
  )
)

(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> new-period u0) ERR-INVALID-THRESHOLD)
    (var-set voting-period new-period)
    (ok true)
  )
)

(define-public (set-quorum-percentage (new-percentage uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (> new-percentage u0) (<= new-percentage u100)) ERR-INVALID-THRESHOLD)
    (var-set quorum-percentage new-percentage)
    (ok true)
  )
)

;; title: governance-dao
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

