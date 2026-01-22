;; title: grocery-rot-timeline-visualizer
;; version: 1.0.0
;; summary: Monitors produce transforming into science experiments in crisper drawer
;; description: A smart contract that tracks grocery purchases and monitors their
;; freshness decay timeline, predicting and visualizing the rot progression.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-item (err u203))
(define-constant err-item-expired (err u204))
(define-constant err-invalid-status (err u205))
(define-constant err-unauthorized (err u206))

;; Item status constants
(define-constant status-fresh u1)
(define-constant status-aging u2)
(define-constant status-questionable u3)
(define-constant status-rotting u4)
(define-constant status-consumed u5)
(define-constant status-discarded u6)

;; Freshness duration by category (in blocks, ~10 min per block)
(define-constant freshness-leafy-greens u1008) ;; ~7 days
(define-constant freshness-vegetables u2016) ;; ~14 days
(define-constant freshness-fruits u2880) ;; ~20 days
(define-constant freshness-dairy u1440) ;; ~10 days
(define-constant freshness-meat u720) ;; ~5 days
(define-constant freshness-other u2016) ;; ~14 days

;; Category constants
(define-constant category-leafy-greens u1)
(define-constant category-vegetables u2)
(define-constant category-fruits u3)
(define-constant category-dairy u4)
(define-constant category-meat u5)
(define-constant category-other u6)

;; data vars
(define-data-var total-items uint u0)
(define-data-var total-consumed uint u0)
(define-data-var total-discarded uint u0)
(define-data-var total-waste-value uint u0)
(define-data-var item-id-nonce uint u0)

;; data maps
;; Grocery item tracking
(define-map grocery-items
  uint
  {
    owner: principal,
    name: (string-ascii 50),
    category: uint,
    purchase-block: uint,
    estimated-cost: uint,
    quantity: uint,
    expiry-block: uint,
    current-status: uint,
    consumed-at: uint,
    discarded-at: uint
  }
)

;; User's grocery inventory
(define-map user-inventory
  { owner: principal, item-index: uint }
  uint
)

;; User statistics
(define-map user-stats
  principal
  {
    total-items: uint,
    items-consumed: uint,
    items-discarded: uint,
    total-waste-value: uint,
    consumption-rate: uint,
    last-purchase: uint
  }
)

;; Item status history (for timeline visualization)
(define-map status-timeline
  { item-id: uint, status: uint }
  uint
)

;; Category statistics
(define-map category-stats
  uint
  {
    total-items: uint,
    consumed-items: uint,
    waste-rate: uint
  }
)

;; public functions

;; Add a new grocery item to track
(define-public (add-grocery-item 
    (name (string-ascii 50)) 
    (category uint) 
    (estimated-cost uint)
    (quantity uint))
  (let
    (
      (owner tx-sender)
      (item-id (var-get item-id-nonce))
      (expiry (calculate-expiry-block category))
      (user-data (default-to
        { total-items: u0, items-consumed: u0, items-discarded: u0, 
          total-waste-value: u0, consumption-rate: u100, last-purchase: u0 }
        (map-get? user-stats owner)))
    )
    (asserts! (> quantity u0) err-invalid-item)
    (asserts! (<= category category-other) err-invalid-item)
    (asserts! (>= category category-leafy-greens) err-invalid-item)
    
    ;; Store grocery item
    (map-set grocery-items item-id {
      owner: owner,
      name: name,
      category: category,
      purchase-block: stacks-block-height,
      estimated-cost: estimated-cost,
      quantity: quantity,
      expiry-block: expiry,
      current-status: status-fresh,
      consumed-at: u0,
      discarded-at: u0
    })
    
    ;; Update user inventory
    (map-set user-inventory
      { owner: owner, item-index: (get total-items user-data) }
      item-id
    )
    
    ;; Initialize status timeline
    (map-set status-timeline { item-id: item-id, status: status-fresh } stacks-block-height)
    
    ;; Update user stats
    (map-set user-stats owner (merge user-data {
      total-items: (+ (get total-items user-data) u1),
      last-purchase: stacks-block-height
    }))
    
    ;; Update category stats
    (let
      (
        (cat-data (default-to
          { total-items: u0, consumed-items: u0, waste-rate: u0 }
          (map-get? category-stats category)))
      )
      (map-set category-stats category (merge cat-data {
        total-items: (+ (get total-items cat-data) u1)
      }))
    )
    
    ;; Update global counters
    (var-set item-id-nonce (+ item-id u1))
    (var-set total-items (+ (var-get total-items) u1))
    
    (ok item-id)
  )
)

;; Mark item as consumed
(define-public (mark-consumed (item-id uint))
  (let
    (
      (owner tx-sender)
      (item (unwrap! (map-get? grocery-items item-id) err-not-found))
      (user-data (unwrap! (map-get? user-stats owner) err-not-found))
    )
    (asserts! (is-eq (get owner item) owner) err-unauthorized)
    (asserts! (is-eq (get current-status item) status-fresh) err-invalid-status)
    
    ;; Update item status
    (map-set grocery-items item-id (merge item {
      current-status: status-consumed,
      consumed-at: stacks-block-height
    }))
    
    ;; Record status change in timeline
    (map-set status-timeline { item-id: item-id, status: status-consumed } stacks-block-height)
    
    ;; Update user stats
    (map-set user-stats owner (merge user-data {
      items-consumed: (+ (get items-consumed user-data) u1),
      consumption-rate: (calculate-consumption-rate 
        (+ (get items-consumed user-data) u1)
        (get total-items user-data))
    }))
    
    ;; Update category stats
    (let
      (
        (cat-data (unwrap! (map-get? category-stats (get category item)) err-not-found))
      )
      (map-set category-stats (get category item) (merge cat-data {
        consumed-items: (+ (get consumed-items cat-data) u1),
        waste-rate: (calculate-waste-rate
          (- (get total-items cat-data) (+ (get consumed-items cat-data) u1))
          (get total-items cat-data))
      }))
    )
    
    ;; Update global counter
    (var-set total-consumed (+ (var-get total-consumed) u1))
    
    (ok true)
  )
)

;; Mark item as discarded (wasted)
(define-public (mark-discarded (item-id uint))
  (let
    (
      (owner tx-sender)
      (item (unwrap! (map-get? grocery-items item-id) err-not-found))
      (user-data (unwrap! (map-get? user-stats owner) err-not-found))
    )
    (asserts! (is-eq (get owner item) owner) err-unauthorized)
    (asserts! (not (is-eq (get current-status item) status-consumed)) err-invalid-status)
    (asserts! (not (is-eq (get current-status item) status-discarded)) err-invalid-status)
    
    ;; Update item status
    (map-set grocery-items item-id (merge item {
      current-status: status-discarded,
      discarded-at: stacks-block-height
    }))
    
    ;; Record status change in timeline
    (map-set status-timeline { item-id: item-id, status: status-discarded } stacks-block-height)
    
    ;; Update user stats
    (map-set user-stats owner (merge user-data {
      items-discarded: (+ (get items-discarded user-data) u1),
      total-waste-value: (+ (get total-waste-value user-data) (get estimated-cost item)),
      consumption-rate: (calculate-consumption-rate 
        (get items-consumed user-data)
        (get total-items user-data))
    }))
    
    ;; Update category stats
    (let
      (
        (cat-data (unwrap! (map-get? category-stats (get category item)) err-not-found))
      )
      (map-set category-stats (get category item) (merge cat-data {
        waste-rate: (calculate-waste-rate
          (- (get total-items cat-data) (get consumed-items cat-data))
          (get total-items cat-data))
      }))
    )
    
    ;; Update global counters
    (var-set total-discarded (+ (var-get total-discarded) u1))
    (var-set total-waste-value (+ (var-get total-waste-value) (get estimated-cost item)))
    
    (ok true)
  )
)

;; read only functions

;; Get grocery item details
(define-read-only (get-grocery-item (item-id uint))
  (ok (map-get? grocery-items item-id))
)

;; Get user's item by index
(define-read-only (get-user-item (owner principal) (index uint))
  (ok (map-get? user-inventory { owner: owner, item-index: index }))
)

;; Get user statistics
(define-read-only (get-user-stats (owner principal))
  (ok (map-get? user-stats owner))
)

;; Get item current freshness status based on time elapsed
(define-read-only (get-item-freshness (item-id uint))
  (match (map-get? grocery-items item-id)
    item
    (let
      (
        (blocks-elapsed (- stacks-block-height (get purchase-block item)))
        (expiry-blocks (- (get expiry-block item) (get purchase-block item)))
      )
      (ok {
        item-id: item-id,
        current-status: (get current-status item),
        calculated-freshness: (calculate-freshness-status blocks-elapsed expiry-blocks),
        blocks-until-expiry: (if (> (get expiry-block item) stacks-block-height)
          (- (get expiry-block item) stacks-block-height)
          u0),
        is-expired: (>= stacks-block-height (get expiry-block item))
      })
    )
    (err err-not-found)
  )
)

;; Get category statistics
(define-read-only (get-category-stats (category uint))
  (ok (map-get? category-stats category))
)

;; Get global waste statistics
(define-read-only (get-global-stats)
  (ok {
    total-items: (var-get total-items),
    total-consumed: (var-get total-consumed),
    total-discarded: (var-get total-discarded),
    total-waste-value: (var-get total-waste-value),
    global-waste-rate: (if (> (var-get total-items) u0)
      (/ (* (var-get total-discarded) u100) (var-get total-items))
      u0)
  })
)

;; Get status timeline for an item
(define-read-only (get-status-at (item-id uint) (status uint))
  (ok (map-get? status-timeline { item-id: item-id, status: status }))
)

;; Check if item is expired
(define-read-only (is-item-expired (item-id uint))
  (match (map-get? grocery-items item-id)
    item (ok (>= stacks-block-height (get expiry-block item)))
    (err err-not-found)
  )
)

;; private functions

;; Calculate expiry block based on category
(define-private (calculate-expiry-block (category uint))
  (+ stacks-block-height
    (if (is-eq category category-leafy-greens)
      freshness-leafy-greens
      (if (is-eq category category-vegetables)
        freshness-vegetables
        (if (is-eq category category-fruits)
          freshness-fruits
          (if (is-eq category category-dairy)
            freshness-dairy
            (if (is-eq category category-meat)
              freshness-meat
              freshness-other
            )
          )
        )
      )
    )
  )
)

;; Calculate freshness status based on elapsed time
(define-private (calculate-freshness-status (elapsed uint) (total-freshness uint))
  (let
    (
      (percentage-elapsed (if (> total-freshness u0)
        (/ (* elapsed u100) total-freshness)
        u100))
    )
    (if (<= percentage-elapsed u25)
      status-fresh
      (if (<= percentage-elapsed u50)
        status-aging
        (if (<= percentage-elapsed u75)
          status-questionable
          status-rotting
        )
      )
    )
  )
)

;; Calculate consumption rate percentage
(define-private (calculate-consumption-rate (consumed uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* consumed u100) total)
  )
)

;; Calculate waste rate percentage
(define-private (calculate-waste-rate (wasted uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* wasted u100) total)
  )
)

