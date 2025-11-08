;; outcomes-tracker
;; Tracks research progress, publications, IP rights, and manages impact metrics and royalty distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-data (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-invalid-percentage (err u205))
(define-constant err-insufficient-royalty (err u206))

;; Data Variables
(define-data-var progress-nonce uint u0)
(define-data-var publication-nonce uint u0)
(define-data-var ip-nonce uint u0)
(define-data-var royalty-nonce uint u0)
(define-data-var communication-nonce uint u0)

;; Milestone completion status
(define-constant milestone-pending u0)
(define-constant milestone-completed u1)
(define-constant milestone-verified u2)

;; Publication types
(define-constant pub-journal u0)
(define-constant pub-conference u1)
(define-constant pub-preprint u2)

;; IP types
(define-constant ip-patent u0)
(define-constant ip-copyright u1)
(define-constant ip-trademark u2)

;; Data Maps
(define-map progress-updates
    { update-id: uint }
    {
        researcher: principal,
        campaign-id: uint,
        milestone-description: (string-ascii 300),
        status: uint,
        evidence: (string-ascii 500),
        verified-by: (optional principal),
        created-at: uint
    }
)

(define-map publications
    { publication-id: uint }
    {
        researcher: principal,
        campaign-id: uint,
        pub-type: uint,
        title: (string-ascii 200),
        venue: (string-ascii 200),
        doi: (optional (string-ascii 100)),
        open-access: bool,
        citation-count: uint,
        created-at: uint
    }
)

(define-map intellectual-property
    { ip-id: uint }
    {
        researcher: principal,
        campaign-id: uint,
        ip-type: uint,
        title: (string-ascii 200),
        description: (string-ascii 500),
        filed-date: uint,
        granted: bool,
        commercialized: bool
    }
)

(define-map ip-ownership
    { ip-id: uint, stakeholder: principal }
    {
        ownership-percentage: uint,
        role: (string-ascii 50)
    }
)

(define-map royalty-distributions
    { royalty-id: uint }
    {
        ip-id: uint,
        total-amount: uint,
        distributed: bool,
        created-at: uint
    }
)

(define-map royalty-claims
    { royalty-id: uint, claimant: principal }
    {
        amount: uint,
        claimed: bool
    }
)

(define-map research-impact
    { campaign-id: uint }
    {
        total-citations: uint,
        follow-on-studies: uint,
        real-world-applications: uint,
        patents-filed: uint,
        last-updated: uint
    }
)

(define-map communications
    { communication-id: uint }
    {
        researcher: principal,
        campaign-id: uint,
        message-type: (string-ascii 50),
        content: (string-ascii 500),
        created-at: uint
    }
)

(define-map funder-communications
    { campaign-id: uint, funder: principal }
    {
        last-update: uint,
        notifications-count: uint
    }
)

(define-map open-access-compliance
    { campaign-id: uint }
    {
        compliant: bool,
        publications-count: uint,
        open-access-count: uint,
        last-checked: uint
    }
)

;; Read-only functions
(define-read-only (get-progress-update (update-id uint))
    (map-get? progress-updates { update-id: update-id })
)

(define-read-only (get-publication (publication-id uint))
    (map-get? publications { publication-id: publication-id })
)

(define-read-only (get-intellectual-property (ip-id uint))
    (map-get? intellectual-property { ip-id: ip-id })
)

(define-read-only (get-ip-ownership (ip-id uint) (stakeholder principal))
    (map-get? ip-ownership { ip-id: ip-id, stakeholder: stakeholder })
)

(define-read-only (get-research-impact (campaign-id uint))
    (default-to 
        { total-citations: u0, follow-on-studies: u0, real-world-applications: u0, patents-filed: u0, last-updated: u0 }
        (map-get? research-impact { campaign-id: campaign-id })
    )
)

(define-read-only (get-royalty-distribution (royalty-id uint))
    (map-get? royalty-distributions { royalty-id: royalty-id })
)

(define-read-only (get-open-access-compliance (campaign-id uint))
    (default-to 
        { compliant: true, publications-count: u0, open-access-count: u0, last-checked: u0 }
        (map-get? open-access-compliance { campaign-id: campaign-id })
    )
)

;; Public functions

;; Submit progress update
(define-public (submit-progress-update (campaign-id uint) (milestone-description (string-ascii 300)) (evidence (string-ascii 500)))
    (let
        (
            (update-id (var-get progress-nonce))
        )
        (map-set progress-updates
            { update-id: update-id }
            {
                researcher: tx-sender,
                campaign-id: campaign-id,
                milestone-description: milestone-description,
                status: milestone-pending,
                evidence: evidence,
                verified-by: none,
                created-at: stacks-block-height
            }
        )
        (var-set progress-nonce (+ update-id u1))
        (ok update-id)
    )
)

;; Verify progress update
(define-public (verify-progress (update-id uint) (verified bool))
    (let
        (
            (update (unwrap! (get-progress-update update-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get status update) milestone-pending) err-invalid-data)
        
        (map-set progress-updates
            { update-id: update-id }
            (merge update {
                status: (if verified milestone-verified milestone-completed),
                verified-by: (some tx-sender)
            })
        )
        (ok true)
    )
)

;; Record publication
(define-public (record-publication 
    (campaign-id uint) 
    (pub-type uint) 
    (title (string-ascii 200)) 
    (venue (string-ascii 200))
    (doi (optional (string-ascii 100)))
    (open-access bool))
    (let
        (
            (publication-id (var-get publication-nonce))
            (compliance (get-open-access-compliance campaign-id))
        )
        (map-set publications
            { publication-id: publication-id }
            {
                researcher: tx-sender,
                campaign-id: campaign-id,
                pub-type: pub-type,
                title: title,
                venue: venue,
                doi: doi,
                open-access: open-access,
                citation-count: u0,
                created-at: stacks-block-height
            }
        )
        
        ;; Update open access compliance
        (map-set open-access-compliance
            { campaign-id: campaign-id }
            {
                compliant: (if open-access true (get compliant compliance)),
                publications-count: (+ (get publications-count compliance) u1),
                open-access-count: (if open-access (+ (get open-access-count compliance) u1) (get open-access-count compliance)),
                last-checked: stacks-block-height
            }
        )
        
        (var-set publication-nonce (+ publication-id u1))
        (ok publication-id)
    )
)

;; Update citation count
(define-public (update-citations (publication-id uint) (new-citation-count uint))
    (let
        (
            (publication (unwrap! (get-publication publication-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get researcher publication)) err-unauthorized)
        
        (map-set publications
            { publication-id: publication-id }
            (merge publication { citation-count: new-citation-count })
        )
        
        ;; Update research impact
        (let
            (
                (impact (get-research-impact (get campaign-id publication)))
            )
            (map-set research-impact
                { campaign-id: (get campaign-id publication) }
                (merge impact { 
                    total-citations: (+ (get total-citations impact) (- new-citation-count (get citation-count publication))),
                    last-updated: stacks-block-height
                })
            )
        )
        (ok true)
    )
)

;; File intellectual property
(define-public (file-ip 
    (campaign-id uint) 
    (ip-type uint) 
    (title (string-ascii 200)) 
    (description (string-ascii 500)))
    (let
        (
            (ip-id (var-get ip-nonce))
            (impact (get-research-impact campaign-id))
        )
        (map-set intellectual-property
            { ip-id: ip-id }
            {
                researcher: tx-sender,
                campaign-id: campaign-id,
                ip-type: ip-type,
                title: title,
                description: description,
                filed-date: stacks-block-height,
                granted: false,
                commercialized: false
            }
        )
        
        ;; Update research impact
        (map-set research-impact
            { campaign-id: campaign-id }
            (merge impact {
                patents-filed: (+ (get patents-filed impact) u1),
                last-updated: stacks-block-height
            })
        )
        
        (var-set ip-nonce (+ ip-id u1))
        (ok ip-id)
    )
)

;; Set IP ownership
(define-public (set-ip-ownership (ip-id uint) (stakeholder principal) (ownership-percentage uint) (role (string-ascii 50)))
    (let
        (
            (ip (unwrap! (get-intellectual-property ip-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get researcher ip)) err-unauthorized)
        (asserts! (<= ownership-percentage u100) err-invalid-percentage)
        
        (map-set ip-ownership
            { ip-id: ip-id, stakeholder: stakeholder }
            {
                ownership-percentage: ownership-percentage,
                role: role
            }
        )
        (ok true)
    )
)

;; Mark IP as granted
(define-public (grant-ip (ip-id uint))
    (let
        (
            (ip (unwrap! (get-intellectual-property ip-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set intellectual-property
            { ip-id: ip-id }
            (merge ip { granted: true })
        )
        (ok true)
    )
)

;; Mark IP as commercialized
(define-public (commercialize-ip (ip-id uint))
    (let
        (
            (ip (unwrap! (get-intellectual-property ip-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get researcher ip)) err-unauthorized)
        (asserts! (get granted ip) err-invalid-data)
        
        (map-set intellectual-property
            { ip-id: ip-id }
            (merge ip { commercialized: true })
        )
        (ok true)
    )
)

;; Distribute royalties
(define-public (distribute-royalties (ip-id uint) (total-amount uint))
    (let
        (
            (ip (unwrap! (get-intellectual-property ip-id) err-not-found))
            (royalty-id (var-get royalty-nonce))
        )
        (asserts! (is-eq tx-sender (get researcher ip)) err-unauthorized)
        (asserts! (get commercialized ip) err-invalid-data)
        (asserts! (> total-amount u0) err-invalid-data)
        
        (map-set royalty-distributions
            { royalty-id: royalty-id }
            {
                ip-id: ip-id,
                total-amount: total-amount,
                distributed: false,
                created-at: stacks-block-height
            }
        )
        
        (var-set royalty-nonce (+ royalty-id u1))
        (ok royalty-id)
    )
)

;; Claim royalty share
(define-public (claim-royalty (royalty-id uint))
    (let
        (
            (royalty (unwrap! (get-royalty-distribution royalty-id) err-not-found))
            (ownership (unwrap! (get-ip-ownership (get ip-id royalty) tx-sender) err-unauthorized))
            (claim-amount (/ (* (get total-amount royalty) (get ownership-percentage ownership)) u100))
        )
        (asserts! (is-none (map-get? royalty-claims { royalty-id: royalty-id, claimant: tx-sender })) err-already-exists)
        (asserts! (> claim-amount u0) err-insufficient-royalty)
        
        (map-set royalty-claims
            { royalty-id: royalty-id, claimant: tx-sender }
            {
                amount: claim-amount,
                claimed: true
            }
        )
        (ok claim-amount)
    )
)

;; Post communication update
(define-public (post-communication (campaign-id uint) (message-type (string-ascii 50)) (content (string-ascii 500)))
    (let
        (
            (communication-id (var-get communication-nonce))
        )
        (map-set communications
            { communication-id: communication-id }
            {
                researcher: tx-sender,
                campaign-id: campaign-id,
                message-type: message-type,
                content: content,
                created-at: stacks-block-height
            }
        )
        (var-set communication-nonce (+ communication-id u1))
        (ok communication-id)
    )
)

;; Update research impact metrics
(define-public (update-impact-metrics 
    (campaign-id uint) 
    (follow-on-studies uint) 
    (real-world-applications uint))
    (let
        (
            (impact (get-research-impact campaign-id))
        )
        (map-set research-impact
            { campaign-id: campaign-id }
            {
                total-citations: (get total-citations impact),
                follow-on-studies: follow-on-studies,
                real-world-applications: real-world-applications,
                patents-filed: (get patents-filed impact),
                last-updated: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Mark funder notification
(define-public (notify-funder (campaign-id uint) (funder principal))
    (let
        (
            (existing (map-get? funder-communications { campaign-id: campaign-id, funder: funder }))
        )
        (match existing
            comm
            (map-set funder-communications
                { campaign-id: campaign-id, funder: funder }
                {
                    last-update: stacks-block-height,
                    notifications-count: (+ (get notifications-count comm) u1)
                }
            )
            (map-set funder-communications
                { campaign-id: campaign-id, funder: funder }
                {
                    last-update: stacks-block-height,
                    notifications-count: u1
                }
            )
        )
        (ok true)
    )
)

