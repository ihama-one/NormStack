;; title: NormStack
;; version: 1.0.0
;; summary: Community-standards governance through transparent rule-making and content-guideline ratification
;; description: NormStack enables communities to propose, discuss, vote on, and ratify
;;   content guidelines and behavioral norms. Proposals go through a structured lifecycle
;;   (draft -> active -> ratified/rejected) with on-chain voting and quorum enforcement.

;; =====================
;; Constants
;; =====================

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u1001))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u1002))
(define-constant ERR-ALREADY-VOTED (err u1003))
(define-constant ERR-VOTING-CLOSED (err u1004))
(define-constant ERR-INVALID-STATUS (err u1005))
(define-constant ERR-QUORUM-NOT-MET (err u1006))
(define-constant ERR-INVALID-INPUT (err u1007))
(define-constant ERR-ALREADY-MEMBER (err u1008))
(define-constant ERR-NOT-MEMBER (err u1009))
(define-constant ERR-VOTING-STILL-ACTIVE (err u1010))

;; Proposal statuses
(define-constant STATUS-DRAFT u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-RATIFIED u2)
(define-constant STATUS-REJECTED u3)

;; Governance parameters
(define-constant VOTING-PERIOD u144) ;; ~1 day in blocks (approx 10-min blocks)
(define-constant QUORUM-THRESHOLD u20) ;; 20% of members must vote
(define-constant APPROVAL-THRESHOLD u60) ;; 60% of votes must be in favor

;; =====================
;; Data Variables
;; =====================

(define-data-var proposal-count uint u0)
(define-data-var member-count uint u0)

;; =====================
;; Data Maps
;; =====================

;; Community members registry
(define-map members
  principal
  { joined-at: uint, is-active: bool }
)

;; Proposals
(define-map proposals
  uint
  {
    title: (string-utf8 100),
    description: (string-utf8 500),
    category: (string-utf8 50),
    proposer: principal,
    status: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint
  }
)

;; Vote tracking (proposal-id, voter) -> vote
(define-map votes
  { proposal-id: uint, voter: principal }
  { in-favor: bool }
)

;; Ratified guidelines registry (sequential id -> proposal-id)
(define-map ratified-guidelines
  uint
  { proposal-id: uint, ratified-at: uint }
)

(define-data-var guideline-count uint u0)

;; =====================
;; Private Functions
;; =====================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-member (account principal))
  (match (map-get? members account)
    member (get is-active member)
    false
  )
)

;; =====================
;; Public Functions
;; =====================

;; --- Membership Management ---

;; Join the community as a member
(define-public (join-community)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? members caller)) ERR-ALREADY-MEMBER)
    (map-set members caller { joined-at: stacks-block-height, is-active: true })
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Owner can add a member directly
(define-public (add-member (account principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? members account)) ERR-ALREADY-MEMBER)
    (map-set members account { joined-at: stacks-block-height, is-active: true })
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

;; Member can leave the community
(define-public (leave-community)
  (let
    (
      (caller tx-sender)
      (member (unwrap! (map-get? members caller) ERR-NOT-MEMBER))
    )
    (asserts! (get is-active member) ERR-NOT-MEMBER)
    (map-set members caller (merge member { is-active: false }))
    (var-set member-count (- (var-get member-count) u1))
    (ok true)
  )
)

;; --- Proposal Lifecycle ---

;; Submit a new community-standard proposal
(define-public (submit-proposal
    (title (string-utf8 100))
    (description (string-utf8 500))
    (category (string-utf8 50))
  )
  (let
    (
      (caller tx-sender)
      (new-id (+ (var-get proposal-count) u1))
    )
    (asserts! (is-member caller) ERR-NOT-MEMBER)
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    (map-set proposals new-id {
      title: title,
      description: description,
      category: category,
      proposer: caller,
      status: STATUS-DRAFT,
      created-at: stacks-block-height,
      voting-ends-at: u0,
      votes-for: u0,
      votes-against: u0,
      total-voters: u0
    })
    (var-set proposal-count new-id)
    (ok new-id)
  )
)

;; Activate voting on a draft proposal (only proposer or owner)
(define-public (activate-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get proposer proposal)) (is-contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-DRAFT) ERR-INVALID-STATUS)
    (map-set proposals proposal-id
      (merge proposal {
        status: STATUS-ACTIVE,
        voting-ends-at: (+ stacks-block-height VOTING-PERIOD)
      })
    )
    (ok true)
  )
)

;; Cast a vote on an active proposal
(define-public (vote (proposal-id uint) (in-favor bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (is-member caller) ERR-NOT-MEMBER)
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get voting-ends-at proposal)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) ERR-ALREADY-VOTED)
    ;; Record the vote
    (map-set votes { proposal-id: proposal-id, voter: caller } { in-favor: in-favor })
    ;; Update tallies
    (map-set proposals proposal-id
      (merge proposal {
        votes-for: (if in-favor (+ (get votes-for proposal) u1) (get votes-for proposal)),
        votes-against: (if in-favor (get votes-against proposal) (+ (get votes-against proposal) u1)),
        total-voters: (+ (get total-voters proposal) u1)
      })
    )
    (ok true)
  )
)

;; Finalize a proposal after the voting period ends
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
      (total-members (var-get member-count))
      (total-votes (get total-voters proposal))
      (votes-for (get votes-for proposal))
      ;; Quorum: percentage of members who voted (multiply first to avoid truncation)
      (quorum-pct (if (> total-members u0) (/ (* total-votes u100) total-members) u0))
      ;; Approval: percentage of votes in favor
      (approval-pct (if (> total-votes u0) (/ (* votes-for u100) total-votes) u0))
    )
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get voting-ends-at proposal)) ERR-VOTING-STILL-ACTIVE)
    ;; Determine outcome
    (if (and (>= quorum-pct QUORUM-THRESHOLD) (>= approval-pct APPROVAL-THRESHOLD))
      (begin
        ;; Ratified - record as an official guideline
        (let
          (
            (new-guideline-id (+ (var-get guideline-count) u1))
          )
          (map-set proposals proposal-id (merge proposal { status: STATUS-RATIFIED }))
          (map-set ratified-guidelines new-guideline-id
            { proposal-id: proposal-id, ratified-at: stacks-block-height }
          )
          (var-set guideline-count new-guideline-id)
          (ok STATUS-RATIFIED)
        )
      )
      (begin
        ;; Rejected
        (map-set proposals proposal-id (merge proposal { status: STATUS-REJECTED }))
        (ok STATUS-REJECTED)
      )
    )
  )
)

;; =====================
;; Read-Only Functions
;; =====================

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get total number of proposals
(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

;; Check if a principal is an active member
(define-read-only (get-member-info (account principal))
  (map-get? members account)
)

;; Get total active member count
(define-read-only (get-member-count)
  (var-get member-count)
)

;; Check if a member has voted on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get a ratified guideline by its index
(define-read-only (get-ratified-guideline (guideline-id uint))
  (map-get? ratified-guidelines guideline-id)
)

;; Get total number of ratified guidelines
(define-read-only (get-guideline-count)
  (var-get guideline-count)
)

;; Check if voting is still open for a proposal
(define-read-only (is-voting-open (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal (and
      (is-eq (get status proposal) STATUS-ACTIVE)
      (<= stacks-block-height (get voting-ends-at proposal))
    )
    false
  )
)
