;; Geodata Verification Network
;; A decentralized crowdsourced mapping data platform with token incentives

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_ALREADY_REGISTERED (err u101))
(define-constant ERR_NOT_REGISTERED (err u102))
(define-constant ERR_INVALID_COORDINATES (err u103))
(define-constant ERR_SUBMISSION_NOT_FOUND (err u104))
(define-constant ERR_ALREADY_VALIDATED (err u105))
(define-constant ERR_INSUFFICIENT_STAKE (err u106))
(define-constant ERR_INSUFFICIENT_VALIDATORS (err u107))
(define-constant ERR_DUPLICATE_VOTE (err u108))
(define-constant ERR_INSUFFICIENT_FUNDS (err u109))
(define-constant ERR_NO_REWARDS (err u110))
(define-constant ERR_INVALID_CATEGORY (err u111))
(define-constant ERR_RATE_LIMIT (err u112))
(define-constant ERR_INVALID_PRECISION (err u113))

(define-constant MINIMUM_VALIDATOR_STAKE u1000000)
(define-constant BASE_SUBMISSION_REWARD u50000)
(define-constant VALIDATOR_REWARD u10000)
(define-constant MINIMUM_VALIDATORS_REQUIRED u3)
(define-constant CONSENSUS_THRESHOLD u66)
(define-constant INITIAL_REPUTATION u100)
(define-constant MAX_REPUTATION u1000)
(define-constant SUBMISSION_COOLDOWN u10)

;; Data Variables
(define-data-var submission-counter uint u0)
(define-data-var validator-counter uint u0)
(define-data-var total-verified-data uint u0)
(define-data-var contract-balance uint u0)

;; Data Maps
(define-map contributors
  principal
  {
    registered-at: uint,
    reputation: uint,
    total-submissions: uint,
    accepted-submissions: uint,
    total-rewards: uint,
    last-submission-block: uint
  }
)

(define-map validators
  principal
  {
    registered-at: uint,
    stake-amount: uint,
    reputation: uint,
    total-validations: uint,
    successful-validations: uint,
    is-active: bool
  }
)

(define-map geodata-submissions
  uint
  {
    contributor: principal,
    latitude: int,
    longitude: int,
    altitude: int,
    precision: uint,
    category: (string-ascii 50),
    description: (string-utf8 500),
    submitted-at: uint,
    validation-count: uint,
    approval-count: uint,
    rejection-count: uint,
    status: (string-ascii 20),
    reward-amount: uint
  }
)

(define-map validation-votes
  { submission-id: uint, validator: principal }
  {
    vote: bool,
    voted-at: uint,
    notes: (string-utf8 200)
  }
)

(define-map pending-rewards
  principal
  uint
)

(define-map submission-metadata
  uint
  {
    region: (string-ascii 100),
    tags: (list 5 (string-ascii 30)),
    accuracy-rating: uint,
    data-source: (string-ascii 50)
  }
)

;; Public Functions

(define-public (register-contributor)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? contributors caller)) ERR_ALREADY_REGISTERED)
    (map-set contributors caller {
      registered-at: stacks-block-height,
      reputation: INITIAL_REPUTATION,
      total-submissions: u0,
      accepted-submissions: u0,
      total-rewards: u0,
      last-submission-block: u0
    })
    (ok true)
  )
)

(define-public (register-validator (stake-amount uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? validators caller)) ERR_ALREADY_REGISTERED)
    (asserts! (>= stake-amount MINIMUM_VALIDATOR_STAKE) ERR_INSUFFICIENT_STAKE)
    
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    (map-set validators caller {
      registered-at: stacks-block-height,
      stake-amount: stake-amount,
      reputation: INITIAL_REPUTATION,
      total-validations: u0,
      successful-validations: u0,
      is-active: true
    })
    
    (var-set validator-counter (+ (var-get validator-counter) u1))
    (ok true)
  )
)

(define-public (submit-geodata 
  (latitude int)
  (longitude int)
  (altitude int)
  (precision uint)
  (category (string-ascii 50))
  (description (string-utf8 500))
  (region (string-ascii 100))
  (tags (list 5 (string-ascii 30)))
  (accuracy-rating uint)
  (data-source (string-ascii 50))
)
  (let
    (
      (caller tx-sender)
      (contributor-data (unwrap! (map-get? contributors caller) ERR_NOT_REGISTERED))
      (submission-id (+ (var-get submission-counter) u1))
      (cooldown-passed (>= (- stacks-block-height (get last-submission-block contributor-data)) SUBMISSION_COOLDOWN))
    )
    (asserts! cooldown-passed ERR_RATE_LIMIT)
    (asserts! (and (>= latitude (- 90000000)) (<= latitude 90000000)) ERR_INVALID_COORDINATES)
    (asserts! (and (>= longitude (- 180000000)) (<= longitude 180000000)) ERR_INVALID_COORDINATES)
    (asserts! (<= precision u100) ERR_INVALID_PRECISION)
    (asserts! (<= accuracy-rating u100) ERR_INVALID_PRECISION)
    
    (map-set geodata-submissions submission-id {
      contributor: caller,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      precision: precision,
      category: category,
      description: description,
      submitted-at: stacks-block-height,
      validation-count: u0,
      approval-count: u0,
      rejection-count: u0,
      status: "pending",
      reward-amount: u0
    })
    
    (map-set submission-metadata submission-id {
      region: region,
      tags: tags,
      accuracy-rating: accuracy-rating,
      data-source: data-source
    })
    
    (map-set contributors caller
      (merge contributor-data {
        total-submissions: (+ (get total-submissions contributor-data) u1),
        last-submission-block: stacks-block-height
      })
    )
    
    (var-set submission-counter submission-id)
    (ok submission-id)
  )
)

(define-public (validate-submission (submission-id uint) (approval bool) (notes (string-utf8 200)))
  (let
    (
      (caller tx-sender)
      (validator-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
      (submission (unwrap! (map-get? geodata-submissions submission-id) ERR_SUBMISSION_NOT_FOUND))
      (vote-key { submission-id: submission-id, validator: caller })
    )
    (asserts! (get is-active validator-data) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status submission) "pending") ERR_ALREADY_VALIDATED)
    (asserts! (is-none (map-get? validation-votes vote-key)) ERR_DUPLICATE_VOTE)
    
    (map-set validation-votes vote-key {
      vote: approval,
      voted-at: stacks-block-height,
      notes: notes
    })
    
    (let
      (
        (new-validation-count (+ (get validation-count submission) u1))
        (new-approval-count (if approval (+ (get approval-count submission) u1) (get approval-count submission)))
        (new-rejection-count (if approval (get rejection-count submission) (+ (get rejection-count submission) u1)))
      )
      (map-set geodata-submissions submission-id
        (merge submission {
          validation-count: new-validation-count,
          approval-count: new-approval-count,
          rejection-count: new-rejection-count
        })
      )
      
      (map-set validators caller
        (merge validator-data {
          total-validations: (+ (get total-validations validator-data) u1)
        })
      )
      
      (ok (>= new-validation-count MINIMUM_VALIDATORS_REQUIRED))
    )
  )
)

(define-public (claim-rewards)
  (let
    (
      (caller tx-sender)
      (reward-amount (default-to u0 (map-get? pending-rewards caller)))
    )
    (asserts! (> reward-amount u0) ERR_NO_REWARDS)
    
    (try! (as-contract (stx-transfer? reward-amount tx-sender caller)))
    
    (map-delete pending-rewards caller)
    (ok reward-amount)
  )
)

(define-public (deactivate-validator)
  (let
    (
      (caller tx-sender)
      (validator-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
    )
    (asserts! (get is-active validator-data) ERR_UNAUTHORIZED)
    
    (try! (as-contract (stx-transfer? (get stake-amount validator-data) tx-sender caller)))
    
    (map-set validators caller
      (merge validator-data { is-active: false })
    )
    (ok true)
  )
)

(define-public (update-contributor-reputation (contributor principal) (new-reputation uint))
  (let
    (
      (contributor-data (unwrap! (map-get? contributors contributor) ERR_NOT_REGISTERED))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-reputation MAX_REPUTATION) ERR_INVALID_PRECISION)
    
    (map-set contributors contributor
      (merge contributor-data { reputation: new-reputation })
    )
    (ok true)
  )
)

;; Private Functions

(define-public (finalize-submission (submission-id uint))
  (let
    (
      (submission (unwrap! (map-get? geodata-submissions submission-id) ERR_SUBMISSION_NOT_FOUND))
      (contributor (get contributor submission))
      (contributor-data (unwrap! (map-get? contributors contributor) ERR_NOT_REGISTERED))
      (approval-percentage (/ (* (get approval-count submission) u100) (get validation-count submission)))
      (is-accepted (>= approval-percentage CONSENSUS_THRESHOLD))
    )
    (asserts! (>= (get validation-count submission) MINIMUM_VALIDATORS_REQUIRED) ERR_INSUFFICIENT_VALIDATORS)
    (asserts! (is-eq (get status submission) "pending") ERR_ALREADY_VALIDATED)
    
    (if is-accepted
      (let
        (
          (base-reward BASE_SUBMISSION_REWARD)
          (reputation-multiplier (/ (get reputation contributor-data) u100))
          (precision-bonus (/ (* (get precision submission) u1000) u100))
          (total-reward (+ base-reward (+ (* base-reward reputation-multiplier) precision-bonus)))
        )
        (map-set geodata-submissions submission-id
          (merge submission {
            status: "verified",
            reward-amount: total-reward
          })
        )
        
        (map-set contributors contributor
          (merge contributor-data {
            accepted-submissions: (+ (get accepted-submissions contributor-data) u1),
            total-rewards: (+ (get total-rewards contributor-data) total-reward),
            reputation: (if (< (get reputation contributor-data) MAX_REPUTATION)
                          (+ (get reputation contributor-data) u10)
                          MAX_REPUTATION)
          })
        )
        
        (map-set pending-rewards contributor
          (+ (default-to u0 (map-get? pending-rewards contributor)) total-reward)
        )
        
        (var-set total-verified-data (+ (var-get total-verified-data) u1))
        (ok true)
      )
      (begin
        (map-set geodata-submissions submission-id
          (merge submission { status: "rejected" })
        )
        
        (map-set contributors contributor
          (merge contributor-data {
            reputation: (if (> (get reputation contributor-data) u10)
                          (- (get reputation contributor-data) u5)
                          u0)
          })
        )
        (ok false)
      )
    )
  )
)

(define-private (distribute-validator-rewards (submission-id uint))
  (ok true)
)

(define-private (calculate-reputation-bonus (reputation uint))
  (if (>= reputation u500)
    u150
    (if (>= reputation u300)
      u125
      (if (>= reputation u150)
        u110
        u100
      )
    )
  )
)

;; Read-Only Functions

(define-read-only (get-submission-details (submission-id uint))
  (ok (map-get? geodata-submissions submission-id))
)

(define-read-only (get-submission-metadata (submission-id uint))
  (ok (map-get? submission-metadata submission-id))
)

(define-read-only (get-contributor-stats (contributor principal))
  (ok (map-get? contributors contributor))
)

(define-read-only (get-validator-info (validator principal))
  (ok (map-get? validators validator))
)

(define-read-only (get-validation-vote (submission-id uint) (validator principal))
  (ok (map-get? validation-votes { submission-id: submission-id, validator: validator }))
)

(define-read-only (get-pending-rewards (user principal))
  (ok (default-to u0 (map-get? pending-rewards user)))
)

(define-read-only (get-total-submissions)
  (ok (var-get submission-counter))
)

(define-read-only (get-total-verified-data)
  (ok (var-get total-verified-data))
)

(define-read-only (get-total-validators)
  (ok (var-get validator-counter))
)

(define-read-only (calculate-potential-reward (precision uint) (reputation uint))
  (let
    (
      (base-reward BASE_SUBMISSION_REWARD)
      (reputation-multiplier (/ reputation u100))
      (precision-bonus (/ (* precision u1000) u100))
    )
    (ok (+ base-reward (+ (* base-reward reputation-multiplier) precision-bonus)))
  )
)

(define-read-only (is-submission-verified (submission-id uint))
  (match (map-get? geodata-submissions submission-id)
    submission (ok (is-eq (get status submission) "verified"))
    (ok false)
  )
)

(define-read-only (get-contributor-reputation (contributor principal))
  (match (map-get? contributors contributor)
    data (ok (get reputation data))
    (ok u0)
  )
)

(define-read-only (get-validator-stake (validator principal))
  (match (map-get? validators validator)
    data (ok (get stake-amount data))
    (ok u0)
  )
)

(define-read-only (can-submit (contributor principal))
  (match (map-get? contributors contributor)
    data (ok (>= (- stacks-block-height (get last-submission-block data)) SUBMISSION_COOLDOWN))
    (ok false)
  )
)

