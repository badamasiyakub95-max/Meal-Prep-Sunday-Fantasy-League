;; title: takeout-order-inevitability-predictor
;; version: 1.0.0
;; summary: Forecasts exact moment tupperware dreams become DoorDash reality
;; description: A smart contract that predicts when meal prep commitments will be abandoned
;; based on user behavior patterns and historical data.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-invalid-commitment (err u103))
(define-constant err-commitment-not-found (err u104))
(define-constant err-invalid-prediction (err u105))
(define-constant err-already-reported (err u106))

;; Commitment status constants
(define-constant status-active u1)
(define-constant status-succeeded u2)
(define-constant status-failed u3)

;; data vars
(define-data-var total-users uint u0)
(define-data-var total-commitments uint u0)
(define-data-var total-failures uint u0)
(define-data-var total-successes uint u0)
(define-data-var commitment-id-nonce uint u0)

;; data maps
;; User registration and profile
(define-map users
  principal
  {
    registered-at: uint,
    total-commitments: uint,
    failed-commitments: uint,
    success-rate: uint,
    last-activity: uint
  }
)

;; Meal prep commitments
(define-map commitments
  uint
  {
    user: principal,
    created-at: uint,
    meal-count: uint,
    predicted-failure-block: uint,
    actual-outcome: uint,
    outcome-reported-at: uint,
    confidence-score: uint
  }
)

;; User commitment history tracking
(define-map user-commitment-list
  { user: principal, commitment-index: uint }
  uint
)

;; Prediction accuracy tracking
(define-map prediction-accuracy
  uint
  {
    predicted-block: uint,
    actual-block: uint,
    variance: uint,
    was-accurate: bool
  }
)

;; public functions

;; Register a new user in the system
(define-public (register-user)
  (let
    (
      (user tx-sender)
    )
    (asserts! (is-none (map-get? users user)) err-already-registered)
    (map-set users user {
      registered-at: stacks-block-height,
      total-commitments: u0,
      failed-commitments: u0,
      success-rate: u100,
      last-activity: stacks-block-height
    })
    (var-set total-users (+ (var-get total-users) u1))
    (ok true)
  )
)

;; Create a new meal prep commitment with prediction
(define-public (create-commitment (meal-count uint))
  (let
    (
      (user tx-sender)
      (user-data (unwrap! (map-get? users user) err-not-registered))
      (commitment-id (var-get commitment-id-nonce))
      (predicted-failure (calculate-failure-block user meal-count))
      (confidence (calculate-confidence-score user))
    )
    (asserts! (> meal-count u0) err-invalid-commitment)
    (asserts! (<= meal-count u21) err-invalid-commitment)
    
    ;; Store the commitment
    (map-set commitments commitment-id {
      user: user,
      created-at: stacks-block-height,
      meal-count: meal-count,
      predicted-failure-block: predicted-failure,
      actual-outcome: u0,
      outcome-reported-at: u0,
      confidence-score: confidence
    })
    
    ;; Update user commitment list
    (map-set user-commitment-list 
      { user: user, commitment-index: (get total-commitments user-data) }
      commitment-id
    )
    
    ;; Update user data
    (map-set users user (merge user-data {
      total-commitments: (+ (get total-commitments user-data) u1),
      last-activity: stacks-block-height
    }))
    
    ;; Update global counters
    (var-set commitment-id-nonce (+ commitment-id u1))
    (var-set total-commitments (+ (var-get total-commitments) u1))
    
    (ok commitment-id)
  )
)

;; Report actual outcome of a commitment
(define-public (report-outcome (commitment-id uint) (succeeded bool))
  (let
    (
      (user tx-sender)
      (commitment (unwrap! (map-get? commitments commitment-id) err-commitment-not-found))
      (user-data (unwrap! (map-get? users user) err-not-registered))
      (outcome-status (if succeeded status-succeeded status-failed))
    )
    (asserts! (is-eq (get user commitment) user) err-owner-only)
    (asserts! (is-eq (get actual-outcome commitment) u0) err-already-reported)
    
    ;; Update commitment with outcome
    (map-set commitments commitment-id (merge commitment {
      actual-outcome: outcome-status,
      outcome-reported-at: stacks-block-height
    }))
    
    ;; Record prediction accuracy
    (if (not succeeded)
      (map-set prediction-accuracy commitment-id {
        predicted-block: (get predicted-failure-block commitment),
        actual-block: stacks-block-height,
        variance: (if (> stacks-block-height (get predicted-failure-block commitment))
                    (- stacks-block-height (get predicted-failure-block commitment))
                    (- (get predicted-failure-block commitment) stacks-block-height)),
        was-accurate: (<= 
          (if (> stacks-block-height (get predicted-failure-block commitment))
            (- stacks-block-height (get predicted-failure-block commitment))
            (- (get predicted-failure-block commitment) stacks-block-height))
          u100)
      })
      true
    )
    
    ;; Update user statistics
    (if succeeded
      (begin
        (var-set total-successes (+ (var-get total-successes) u1))
        (map-set users user (merge user-data {
          success-rate: (calculate-success-rate 
            (+ (- (get total-commitments user-data) (get failed-commitments user-data)) u1)
            (+ (get total-commitments user-data) u1)),
          last-activity: stacks-block-height
        }))
      )
      (begin
        (var-set total-failures (+ (var-get total-failures) u1))
        (map-set users user (merge user-data {
          failed-commitments: (+ (get failed-commitments user-data) u1),
          success-rate: (calculate-success-rate 
            (- (get total-commitments user-data) (+ (get failed-commitments user-data) u1))
            (+ (get total-commitments user-data) u1)),
          last-activity: stacks-block-height
        }))
      )
    )
    
    (ok true)
  )
)

;; read only functions

;; Get user profile information
(define-read-only (get-user-profile (user principal))
  (ok (map-get? users user))
)

;; Get commitment details
(define-read-only (get-commitment (commitment-id uint))
  (ok (map-get? commitments commitment-id))
)

;; Get user's commitment by index
(define-read-only (get-user-commitment (user principal) (index uint))
  (ok (map-get? user-commitment-list { user: user, commitment-index: index }))
)

;; Get prediction accuracy for a commitment
(define-read-only (get-prediction-accuracy (commitment-id uint))
  (ok (map-get? prediction-accuracy commitment-id))
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-users: (var-get total-users),
    total-commitments: (var-get total-commitments),
    total-failures: (var-get total-failures),
    total-successes: (var-get total-successes),
    global-failure-rate: (if (> (var-get total-commitments) u0)
      (/ (* (var-get total-failures) u100) (var-get total-commitments))
      u0)
  })
)

;; Check if user is registered
(define-read-only (is-user-registered (user principal))
  (ok (is-some (map-get? users user)))
)

;; private functions

;; Calculate predicted failure block based on user history and meal count
(define-private (calculate-failure-block (user principal) (meal-count uint))
  (let
    (
      (user-data (default-to 
        { registered-at: stacks-block-height, total-commitments: u0, failed-commitments: u0, success-rate: u100, last-activity: stacks-block-height }
        (map-get? users user)))
      (base-survival-blocks u144) ;; ~1 day in blocks
      (meal-factor (/ (* meal-count u72) u7)) ;; Each meal adds blocks
      (history-modifier (if (> (get total-commitments user-data) u0)
        (/ (* (get success-rate user-data) u100) u100)
        u100))
    )
    (+ stacks-block-height 
      (/ (* (+ base-survival-blocks meal-factor) history-modifier) u100))
  )
)

;; Calculate confidence score for prediction
(define-private (calculate-confidence-score (user principal))
  (let
    (
      (user-data (default-to 
        { registered-at: stacks-block-height, total-commitments: u0, failed-commitments: u0, success-rate: u100, last-activity: stacks-block-height }
        (map-get? users user)))
    )
    (if (< (get total-commitments user-data) u3)
      u50 ;; Low confidence for new users
      (if (> (get total-commitments user-data) u10)
        u95 ;; High confidence with lots of data
        u75 ;; Medium confidence
      )
    )
  )
)

;; Calculate success rate percentage
(define-private (calculate-success-rate (successes uint) (total uint))
  (if (is-eq total u0)
    u100
    (/ (* successes u100) total)
  )
)

