;; title: parts-inventory-matcher
;; version: 1.0.0
;; summary: Smart contract for matching maintenance parts demand with supplier inventory
;; description: Manages supplier inventory, verifies parts compatibility, and optimizes sourcing decisions

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_SUPPLIER_NOT_FOUND (err u101))
(define-constant ERR_INVENTORY_NOT_FOUND (err u102))
(define-constant ERR_INSUFFICIENT_INVENTORY (err u103))
(define-constant ERR_INVALID_PARAMETERS (err u104))
(define-constant ERR_SUPPLIER_ALREADY_EXISTS (err u105))
(define-constant ERR_DEMAND_REQUEST_NOT_FOUND (err u106))
(define-constant ERR_INCOMPATIBLE_PARTS (err u107))

;; Data Variables
(define-data-var next-supplier-id uint u1)
(define-data-var next-demand-id uint u1)
(define-data-var total-suppliers uint u0)
(define-data-var total-inventory-items uint u0)
(define-data-var total-matched-orders uint u0)

;; Data Maps
(define-map suppliers
  { supplier-id: (string-ascii 64) }
  {
    name: (string-ascii 128),
    owner: principal,
    location: (string-ascii 128),
    contact-info: (string-ascii 256),
    verified: bool,
    rating: uint,
    total-orders: uint,
    created-at: uint,
    active: bool
  }
)

(define-map parts-inventory
  { supplier-id: (string-ascii 64), part-id: (string-ascii 64) }
  {
    part-name: (string-ascii 128),
    category: (string-ascii 64),
    quantity: uint,
    price: uint,
    lead-time: uint,
    compatibility-tags: (string-ascii 256),
    last-updated: uint,
    available: bool
  }
)

(define-map demand-requests
  { demand-id: uint }
  {
    requester: principal,
    part-id: (string-ascii 64),
    part-name: (string-ascii 128),
    quantity-needed: uint,
    max-price: uint,
    urgency-level: uint,
    required-by: uint,
    compatibility-requirements: (string-ascii 256),
    created-at: uint,
    status: (string-ascii 32)
  }
)

(define-map parts-matching
  { demand-id: uint, supplier-id: (string-ascii 64) }
  {
    part-id: (string-ascii 64),
    matched-quantity: uint,
    quoted-price: uint,
    estimated-delivery: uint,
    compatibility-score: uint,
    match-created: uint,
    status: (string-ascii 32)
  }
)

(define-map supplier-performance
  { supplier-id: (string-ascii 64) }
  {
    total-matches: uint,
    successful-deliveries: uint,
    average-lead-time: uint,
    reliability-score: uint,
    last-performance-update: uint
  }
)

(define-map parts-compatibility
  { part-category: (string-ascii 64) }
  {
    compatible-categories: (list 10 (string-ascii 64)),
    compatibility-rules: (string-ascii 512),
    last-updated: uint
  }
)

;; Public Functions

;; Register a new supplier
(define-public (register-supplier (supplier-id (string-ascii 64)) (name (string-ascii 128)) (location (string-ascii 128)) (contact-info (string-ascii 256)))
  (begin
    (asserts! (is-none (map-get? suppliers { supplier-id: supplier-id })) ERR_SUPPLIER_ALREADY_EXISTS)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      {
        name: name,
        owner: tx-sender,
        location: location,
        contact-info: contact-info,
        verified: false,
        rating: u100,
        total-orders: u0,
        created-at: block-height,
        active: true
      }
    )
    
    (map-set supplier-performance
      { supplier-id: supplier-id }
      {
        total-matches: u0,
        successful-deliveries: u0,
        average-lead-time: u0,
        reliability-score: u100,
        last-performance-update: block-height
      }
    )
    
    (var-set total-suppliers (+ (var-get total-suppliers) u1))
    (var-set next-supplier-id (+ (var-get next-supplier-id) u1))
    
    (ok supplier-id)
  )
)

;; Add inventory item for supplier
(define-public (add-inventory-item (supplier-id (string-ascii 64)) (part-id (string-ascii 64)) (part-name (string-ascii 128)) (category (string-ascii 64)) (quantity uint) (price uint) (lead-time uint) (compatibility-tags (string-ascii 256)))
  (let
    (
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
    )
    
    (asserts! (is-eq tx-sender (get owner supplier-data)) ERR_NOT_AUTHORIZED)
    (asserts! (get active supplier-data) ERR_SUPPLIER_NOT_FOUND)
    (asserts! (> quantity u0) ERR_INVALID_PARAMETERS)
    (asserts! (> price u0) ERR_INVALID_PARAMETERS)
    
    (map-set parts-inventory
      { supplier-id: supplier-id, part-id: part-id }
      {
        part-name: part-name,
        category: category,
        quantity: quantity,
        price: price,
        lead-time: lead-time,
        compatibility-tags: compatibility-tags,
        last-updated: block-height,
        available: true
      }
    )
    
    (var-set total-inventory-items (+ (var-get total-inventory-items) u1))
    
    (ok part-id)
  )
)

;; Create demand request
(define-public (create-demand-request (part-id (string-ascii 64)) (part-name (string-ascii 128)) (quantity-needed uint) (max-price uint) (urgency-level uint) (required-by uint) (compatibility-requirements (string-ascii 256)))
  (let
    (
      (demand-id (var-get next-demand-id))
    )
    
    (asserts! (> quantity-needed u0) ERR_INVALID_PARAMETERS)
    (asserts! (> max-price u0) ERR_INVALID_PARAMETERS)
    (asserts! (<= urgency-level u5) ERR_INVALID_PARAMETERS)
    (asserts! (> required-by block-height) ERR_INVALID_PARAMETERS)
    
    (map-set demand-requests
      { demand-id: demand-id }
      {
        requester: tx-sender,
        part-id: part-id,
        part-name: part-name,
        quantity-needed: quantity-needed,
        max-price: max-price,
        urgency-level: urgency-level,
        required-by: required-by,
        compatibility-requirements: compatibility-requirements,
        created-at: block-height,
        status: "pending"
      }
    )
    
    (var-set next-demand-id (+ demand-id u1))
    
    (ok demand-id)
  )
)

;; Match demand with supplier inventory
(define-public (match-parts-demand (demand-id uint) (supplier-id (string-ascii 64)) (part-id (string-ascii 64)))
  (let
    (
      (demand-data (unwrap! (map-get? demand-requests { demand-id: demand-id }) ERR_DEMAND_REQUEST_NOT_FOUND))
      (inventory-data (unwrap! (map-get? parts-inventory { supplier-id: supplier-id, part-id: part-id }) ERR_INVENTORY_NOT_FOUND))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
    )
    
    (asserts! (get available inventory-data) ERR_INVENTORY_NOT_FOUND)
    (asserts! (>= (get quantity inventory-data) (get quantity-needed demand-data)) ERR_INSUFFICIENT_INVENTORY)
    (asserts! (<= (get price inventory-data) (get max-price demand-data)) ERR_INVALID_PARAMETERS)
    (asserts! (get active supplier-data) ERR_SUPPLIER_NOT_FOUND)
    
    ;; Calculate compatibility score (simplified)
    (let
      (
        (compatibility-score (calculate-compatibility-score (get compatibility-requirements demand-data) (get compatibility-tags inventory-data)))
        (estimated-delivery (+ block-height (get lead-time inventory-data)))
      )
      
      (asserts! (>= compatibility-score u50) ERR_INCOMPATIBLE_PARTS)
      
      ;; Create matching record
      (map-set parts-matching
        { demand-id: demand-id, supplier-id: supplier-id }
        {
          part-id: part-id,
          matched-quantity: (get quantity-needed demand-data),
          quoted-price: (get price inventory-data),
          estimated-delivery: estimated-delivery,
          compatibility-score: compatibility-score,
          match-created: block-height,
          status: "matched"
        }
      )
      
      ;; Update demand status
      (map-set demand-requests
        { demand-id: demand-id }
        (merge demand-data { status: "matched" })
      )
      
      ;; Update supplier performance
      (let
        (
          (perf-data (default-to
            { total-matches: u0, successful-deliveries: u0, average-lead-time: u0, reliability-score: u100, last-performance-update: block-height }
            (map-get? supplier-performance { supplier-id: supplier-id })
          ))
        )
        (map-set supplier-performance
          { supplier-id: supplier-id }
          (merge perf-data {
            total-matches: (+ (get total-matches perf-data) u1),
            last-performance-update: block-height
          })
        )
      )
      
      (var-set total-matched-orders (+ (var-get total-matched-orders) u1))
      
      (ok { demand-id: demand-id, supplier-id: supplier-id, compatibility-score: compatibility-score })
    )
  )
)

;; Update inventory quantities
(define-public (update-inventory-quantity (supplier-id (string-ascii 64)) (part-id (string-ascii 64)) (new-quantity uint))
  (let
    (
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
      (inventory-data (unwrap! (map-get? parts-inventory { supplier-id: supplier-id, part-id: part-id }) ERR_INVENTORY_NOT_FOUND))
    )
    
    (asserts! (is-eq tx-sender (get owner supplier-data)) ERR_NOT_AUTHORIZED)
    
    (map-set parts-inventory
      { supplier-id: supplier-id, part-id: part-id }
      (merge inventory-data {
        quantity: new-quantity,
        available: (> new-quantity u0),
        last-updated: block-height
      })
    )
    
    (ok new-quantity)
  )
)

;; Verify supplier
(define-public (verify-supplier (supplier-id (string-ascii 64)))
  (let
    (
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
    )
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      (merge supplier-data { verified: true })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get supplier information
(define-read-only (get-supplier (supplier-id (string-ascii 64)))
  (map-get? suppliers { supplier-id: supplier-id })
)

;; Get inventory item
(define-read-only (get-inventory-item (supplier-id (string-ascii 64)) (part-id (string-ascii 64)))
  (map-get? parts-inventory { supplier-id: supplier-id, part-id: part-id })
)

;; Get demand request
(define-read-only (get-demand-request (demand-id uint))
  (map-get? demand-requests { demand-id: demand-id })
)

;; Get parts matching
(define-read-only (get-parts-matching (demand-id uint) (supplier-id (string-ascii 64)))
  (map-get? parts-matching { demand-id: demand-id, supplier-id: supplier-id })
)

;; Get supplier performance
(define-read-only (get-supplier-performance (supplier-id (string-ascii 64)))
  (map-get? supplier-performance { supplier-id: supplier-id })
)

;; Get marketplace statistics
(define-read-only (get-marketplace-stats)
  {
    total-suppliers: (var-get total-suppliers),
    total-inventory-items: (var-get total-inventory-items),
    total-matched-orders: (var-get total-matched-orders),
    next-supplier-id: (var-get next-supplier-id),
    next-demand-id: (var-get next-demand-id)
  }
)

;; Check parts availability
(define-read-only (check-parts-availability (supplier-id (string-ascii 64)) (part-id (string-ascii 64)) (required-quantity uint))
  (match (map-get? parts-inventory { supplier-id: supplier-id, part-id: part-id })
    inventory-data {
      available: (and (get available inventory-data) (>= (get quantity inventory-data) required-quantity)),
      current-quantity: (get quantity inventory-data),
      price: (get price inventory-data),
      lead-time: (get lead-time inventory-data)
    }
    { available: false, current-quantity: u0, price: u0, lead-time: u0 }
  )
)

;; Get supplier rating
(define-read-only (get-supplier-rating (supplier-id (string-ascii 64)))
  (match (map-get? supplier-performance { supplier-id: supplier-id })
    perf-data (get reliability-score perf-data)
    u0
  )
)

;; Private Functions

;; Calculate compatibility score between requirements and tags
(define-private (calculate-compatibility-score (requirements (string-ascii 256)) (tags (string-ascii 256)))
  ;; Simplified compatibility calculation - in production would use more complex matching
  (if (is-eq requirements tags)
    u100
    (if (> (len requirements) u0)
      u75
      u50
    )
  )
)

;; Calculate optimal supplier based on multiple criteria
(define-private (calculate-supplier-score (supplier-id (string-ascii 64)) (price uint) (lead-time uint) (urgency uint))
  (let
    (
      (perf-data (default-to
        { total-matches: u0, successful-deliveries: u0, average-lead-time: u0, reliability-score: u100, last-performance-update: block-height }
        (map-get? supplier-performance { supplier-id: supplier-id })
      ))
      (reliability-weight u40)
      (price-weight u30)
      (time-weight u30)
    )
    ;; Simplified scoring algorithm - would be more complex in production
    (+ 
      (/ (* (get reliability-score perf-data) reliability-weight) u100)
      (/ (* (- u100 (if (< price u100) price u100)) price-weight) u100)
      (/ (* (- u100 (if (< lead-time u100) lead-time u100)) time-weight) u100)
    )
  )
)

