;; grant-distributor
;; Manages research proposal listings, peer review, funding campaigns, and milestone-based fund distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-campaign-not-active (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-milestone-not-approved (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var proposal-nonce uint u0)
(define-data-var campaign-nonce uint u0)
(define-data-var milestone-nonce uint u0)

;; Proposal status types
(define-constant status-submitted u0)
(define-constant status-under-review u1)
(define-constant status-approved u2)
(define-constant status-rejected u3)

;; Campaign types
(define-constant campaign-all-or-nothing u0)
(define-constant campaign-flexible u1)

;; Campaign status
(define-constant campaign-active u0)
(define-constant campaign-successful u1)
(define-constant campaign-failed u2)

;; Data Maps
(define-map proposals
    { proposal-id: uint }
    {
        researcher: principal,
        title: (string-ascii 100),
        methodology: (string-ascii 500),
        expected-outcomes: (string-ascii 500),
        budget: uint,
        status: uint,
        reviewer: (optional principal),
        review-notes: (optional (string-ascii 500)),
        created-at: uint
    }
)

(define-map campaigns
    { campaign-id: uint }
    {
        proposal-id: uint,
        researcher: principal,
        campaign-type: uint,
        target-amount: uint,
        current-amount: uint,
        deadline: uint,
        status: uint,
        created-at: uint
    }
)

(define-map contributions
    { campaign-id: uint, contributor: principal }
    {
        amount: uint,
        contributed-at: uint
    }
)

(define-map milestones
    { milestone-id: uint }
    {
        campaign-id: uint,
        description: (string-ascii 300),
        amount: uint,
        approved: bool,
        released: bool,
        approval-votes: uint,
        created-at: uint
    }
)

(define-map milestone-voters
    { milestone-id: uint, voter: principal }
    { voted: bool }
)

(define-map campaign-total-contributions
    { campaign-id: uint }
    { total: uint }
)

(define-map budget-modifications
    { proposal-id: uint, modification-id: uint }
    {
        new-budget: uint,
        reason: (string-ascii 500),
        approved: bool,
        created-at: uint
    }
)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-campaign (campaign-id uint))
    (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-contribution (campaign-id uint) (contributor principal))
    (map-get? contributions { campaign-id: campaign-id, contributor: contributor })
)

(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-campaign-total (campaign-id uint))
    (default-to { total: u0 } (map-get? campaign-total-contributions { campaign-id: campaign-id }))
)

;; Public functions

;; Submit research proposal
(define-public (submit-proposal (title (string-ascii 100)) (methodology (string-ascii 500)) (expected-outcomes (string-ascii 500)) (budget uint))
    (let
        (
            (proposal-id (var-get proposal-nonce))
        )
        (asserts! (> budget u0) err-invalid-amount)
        (map-set proposals
            { proposal-id: proposal-id }
            {
                researcher: tx-sender,
                title: title,
                methodology: methodology,
                expected-outcomes: expected-outcomes,
                budget: budget,
                status: status-submitted,
                reviewer: none,
                review-notes: none,
                created-at: stacks-block-height
            }
        )
        (var-set proposal-nonce (+ proposal-id u1))
        (ok proposal-id)
    )
)

;; Assign peer reviewer to proposal
(define-public (assign-reviewer (proposal-id uint) (reviewer principal))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get status proposal) status-submitted) err-invalid-status)
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal { 
                reviewer: (some reviewer),
                status: status-under-review
            })
        )
        (ok true)
    )
)

;; Peer review decision
(define-public (review-proposal (proposal-id uint) (approved bool) (notes (string-ascii 500)))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-not-found))
        )
        (asserts! (is-eq (some tx-sender) (get reviewer proposal)) err-unauthorized)
        (asserts! (is-eq (get status proposal) status-under-review) err-invalid-status)
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal {
                status: (if approved status-approved status-rejected),
                review-notes: (some notes)
            })
        )
        (ok approved)
    )
)

;; Create funding campaign after approval
(define-public (create-campaign (proposal-id uint) (campaign-type uint) (target-amount uint) (deadline uint))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-not-found))
            (campaign-id (var-get campaign-nonce))
        )
        (asserts! (is-eq tx-sender (get researcher proposal)) err-unauthorized)
        (asserts! (is-eq (get status proposal) status-approved) err-invalid-status)
        (asserts! (> target-amount u0) err-invalid-amount)
        (asserts! (> deadline stacks-block-height) err-invalid-amount)
        (map-set campaigns
            { campaign-id: campaign-id }
            {
                proposal-id: proposal-id,
                researcher: (get researcher proposal),
                campaign-type: campaign-type,
                target-amount: target-amount,
                current-amount: u0,
                deadline: deadline,
                status: campaign-active,
                created-at: stacks-block-height
            }
        )
        (var-set campaign-nonce (+ campaign-id u1))
        (ok campaign-id)
    )
)

;; Contribute to campaign
(define-public (contribute (campaign-id uint) (amount uint))
    (let
        (
            (campaign (unwrap! (get-campaign campaign-id) err-not-found))
            (existing-contribution (get-contribution campaign-id tx-sender))
            (current-total (get total (get-campaign-total campaign-id)))
        )
        (asserts! (is-eq (get status campaign) campaign-active) err-campaign-not-active)
        (asserts! (<= stacks-block-height (get deadline campaign)) err-campaign-not-active)
        (asserts! (> amount u0) err-invalid-amount)
        
        ;; Transfer STX to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update or create contribution record
        (match existing-contribution
            contrib
            (map-set contributions
                { campaign-id: campaign-id, contributor: tx-sender }
                { 
                    amount: (+ (get amount contrib) amount),
                    contributed-at: stacks-block-height
                }
            )
            (map-set contributions
                { campaign-id: campaign-id, contributor: tx-sender }
                { 
                    amount: amount,
                    contributed-at: stacks-block-height
                }
            )
        )
        
        ;; Update campaign total
        (map-set campaign-total-contributions
            { campaign-id: campaign-id }
            { total: (+ current-total amount) }
        )
        
        ;; Update campaign current amount
        (map-set campaigns
            { campaign-id: campaign-id }
            (merge campaign { current-amount: (+ (get current-amount campaign) amount) })
        )
        (ok true)
    )
)

;; Finalize campaign after deadline
(define-public (finalize-campaign (campaign-id uint))
    (let
        (
            (campaign (unwrap! (get-campaign campaign-id) err-not-found))
        )
        (asserts! (> stacks-block-height (get deadline campaign)) err-campaign-not-active)
        (asserts! (is-eq (get status campaign) campaign-active) err-invalid-status)
        
        (let
            (
                (target-met (>= (get current-amount campaign) (get target-amount campaign)))
                (new-status (if target-met campaign-successful campaign-failed))
            )
            (map-set campaigns
                { campaign-id: campaign-id }
                (merge campaign { status: new-status })
            )
            (ok target-met)
        )
    )
)

;; Create milestone for fund release
(define-public (create-milestone (campaign-id uint) (description (string-ascii 300)) (amount uint))
    (let
        (
            (campaign (unwrap! (get-campaign campaign-id) err-not-found))
            (milestone-id (var-get milestone-nonce))
        )
        (asserts! (is-eq tx-sender (get researcher campaign)) err-unauthorized)
        (asserts! (is-eq (get status campaign) campaign-successful) err-invalid-status)
        (asserts! (> amount u0) err-invalid-amount)
        
        (map-set milestones
            { milestone-id: milestone-id }
            {
                campaign-id: campaign-id,
                description: description,
                amount: amount,
                approved: false,
                released: false,
                approval-votes: u0,
                created-at: stacks-block-height
            }
        )
        (var-set milestone-nonce (+ milestone-id u1))
        (ok milestone-id)
    )
)

;; Vote to approve milestone
(define-public (approve-milestone (milestone-id uint))
    (let
        (
            (milestone (unwrap! (get-milestone milestone-id) err-not-found))
            (campaign (unwrap! (get-campaign (get campaign-id milestone)) err-not-found))
            (contribution (unwrap! (get-contribution (get campaign-id milestone) tx-sender) err-unauthorized))
        )
        (asserts! (is-none (map-get? milestone-voters { milestone-id: milestone-id, voter: tx-sender })) err-already-exists)
        
        (map-set milestone-voters
            { milestone-id: milestone-id, voter: tx-sender }
            { voted: true }
        )
        
        (let
            (
                (new-votes (+ (get approval-votes milestone) u1))
            )
            (map-set milestones
                { milestone-id: milestone-id }
                (merge milestone { 
                    approval-votes: new-votes,
                    approved: (>= new-votes u3)
                })
            )
            (ok true)
        )
    )
)

;; Release milestone funds
(define-public (release-milestone-funds (milestone-id uint))
    (let
        (
            (milestone (unwrap! (get-milestone milestone-id) err-not-found))
            (campaign (unwrap! (get-campaign (get campaign-id milestone)) err-not-found))
        )
        (asserts! (get approved milestone) err-milestone-not-approved)
        (asserts! (not (get released milestone)) err-already-exists)
        (asserts! (is-eq tx-sender (get researcher campaign)) err-unauthorized)
        
        ;; Transfer funds to researcher
        (try! (as-contract (stx-transfer? (get amount milestone) tx-sender (get researcher campaign))))
        
        (map-set milestones
            { milestone-id: milestone-id }
            (merge milestone { released: true })
        )
        (ok true)
    )
)

;; Request budget modification
(define-public (request-budget-modification (proposal-id uint) (modification-id uint) (new-budget uint) (reason (string-ascii 500)))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get researcher proposal)) err-unauthorized)
        (asserts! (> new-budget u0) err-invalid-amount)
        
        (map-set budget-modifications
            { proposal-id: proposal-id, modification-id: modification-id }
            {
                new-budget: new-budget,
                reason: reason,
                approved: false,
                created-at: stacks-block-height
            }
        )
        (ok true)
    )
)

