;; title: emergency-repair-coordinator
;; version: 1.0.0
;; summary: Smart contract for coordinating emergency equipment repairs and expedited parts delivery
;; description: Manages emergency repair requests, prioritizes urgent orders, and minimizes equipment downtime

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_EMERGENCY_NOT_FOUND (err u201))
(define-constant ERR_INVALID_PARAMETERS (err u202))
(define-constant ERR_EMERGENCY_ALREADY_EXISTS (err u203))
(define-constant ERR_ORDER_NOT_FOUND (err u204))
(define-constant ERR_REPAIR_COMPLETED (err u205))
(define-constant ERR_INSUFFICIENT_PRIORITY (err u206))
(define-constant ERR_DELIVERY_FAILED (err u207))

;; Priority levels
(define-constant PRIORITY_CRITICAL u1)
(define-constant PRIORITY_HIGH u2)
(define-constant PRIORITY_MEDIUM u3)
(define-constant PRIORITY_LOW u4)
(define-constant PRIORITY_ROUTINE u5)

;; Data Variables
(define-data-var next-emergency-id uint u1)
(define-data-var next-order-id uint u1)
(define-data-var total-emergency-requests uint u0)
(define-data-var total-expedited-orders uint u0)
(define-data-var total-downtime-saved uint u0)

;; Data Maps
(define-map emergency-requests
  { emergency-id: uint }
  {
    requester: principal,
    equipment-id: (string-ascii 64),
    failure-type: (string-ascii 128),
    priority-level: uint,
    required-parts: (list 10 (string-ascii 64)),
    estimated-downtime: uint,
    created-at: uint,
    target-resolution: uint,
    status: (string-ascii 32),
    assigned-technician: (optional principal)
  }
)

(define-map expedited-orders
  { order-id: uint }
  {
    emergency-id: uint,
    supplier-id: (string-ascii 64),
    part-id: (string-ascii 64),
    quantity: uint,
    expedite-fee: uint,
    delivery-method: (string-ascii 64),
    tracking-info: (string-ascii 128),
    estimated-delivery: uint,
    created-at: uint,
    status: (string-ascii 32)
  }
)

(define-map repair-coordination
  { emergency-id: uint }
  {
    technician: principal,
    parts-received: (list 10 (string-ascii 64)),
    repair-start-time: uint,
    repair-end-time: uint,
    downtime-duration: uint,
    completion-status: (string-ascii 32),
    quality-rating: uint,
    notes: (string-ascii 512)
  }
)

(define-map equipment-registry
  { equipment-id: (string-ascii 64) }
  {
    owner: principal,
    equipment-type: (string-ascii 64),
    critical-level: uint,
    location: (string-ascii 128),
    maintenance-history: (list 5 uint),
    downtime-cost-per-hour: uint,
    last-maintenance: uint
  }
)

(define-map emergency-metrics
  { emergency-id: uint }
  {
    response-time: uint,
    parts-procurement-time: uint,
    repair-completion-time: uint,
    total-downtime: uint,
    cost-impact: uint,
    efficiency-score: uint
  }
)

(define-map delivery-tracking
  { order-id: uint }
  {
    current-location: (string-ascii 128),
    delivery-status: (string-ascii 32),
    estimated-arrival: uint,
    delivery-updates: (list 5 (string-ascii 256)),
    delivery-confirmation: bool
  }
)

;; Public Functions

;; Register equipment for emergency coordination
(define-public (register-equipment (equipment-id (string-ascii 64)) (equipment-type (string-ascii 64)) (critical-level uint) (location (string-ascii 128)) (downtime-cost-per-hour uint))
  (begin
    (asserts! (<= critical-level u5) ERR_INVALID_PARAMETERS)
    (asserts! (> downtime-cost-per-hour u0) ERR_INVALID_PARAMETERS)
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      {
        owner: tx-sender,
        equipment-type: equipment-type,
        critical-level: critical-level,
        location: location,
        maintenance-history: (list),
        downtime-cost-per-hour: downtime-cost-per-hour,
        last-maintenance: block-height
      }
    )
    
    (ok equipment-id)
  )
)

;; Create emergency repair request
(define-public (create-emergency-request (equipment-id (string-ascii 64)) (failure-type (string-ascii 128)) (priority-level uint) (required-parts (list 10 (string-ascii 64))) (estimated-downtime uint))
  (let
    (
      (emergency-id (var-get next-emergency-id))
      (equipment-data (map-get? equipment-registry { equipment-id: equipment-id }))
    )
    
    (asserts! (<= priority-level u5) ERR_INVALID_PARAMETERS)
    (asserts! (> estimated-downtime u0) ERR_INVALID_PARAMETERS)
    
    ;; Calculate target resolution time based on priority
    (let
      (
        (target-resolution (+ block-height 
          (if (is-eq priority-level PRIORITY_CRITICAL) u24
            (if (is-eq priority-level PRIORITY_HIGH) u72
              (if (is-eq priority-level PRIORITY_MEDIUM) u168
                u336
              )
            )
          )
        ))
      )
      
      (map-set emergency-requests
        { emergency-id: emergency-id }
        {
          requester: tx-sender,
          equipment-id: equipment-id,
          failure-type: failure-type,
          priority-level: priority-level,
          required-parts: required-parts,
          estimated-downtime: estimated-downtime,
          created-at: block-height,
          target-resolution: target-resolution,
          status: "pending",
          assigned-technician: none
        }
      )
      
      (map-set emergency-metrics
        { emergency-id: emergency-id }
        {
          response-time: u0,
          parts-procurement-time: u0,
          repair-completion-time: u0,
          total-downtime: u0,
          cost-impact: u0,
          efficiency-score: u0
        }
      )
      
      (var-set total-emergency-requests (+ (var-get total-emergency-requests) u1))
      (var-set next-emergency-id (+ emergency-id u1))
      
      (ok emergency-id)
    )
  )
)

;; Process expedited parts order
(define-public (process-expedited-order (emergency-id uint) (supplier-id (string-ascii 64)) (part-id (string-ascii 64)) (quantity uint) (expedite-fee uint) (delivery-method (string-ascii 64)))
  (let
    (
      (emergency-data (unwrap! (map-get? emergency-requests { emergency-id: emergency-id }) ERR_EMERGENCY_NOT_FOUND))
      (order-id (var-get next-order-id))
    )
    
    (asserts! (> quantity u0) ERR_INVALID_PARAMETERS)
    (asserts! (>= (get priority-level emergency-data) PRIORITY_HIGH) ERR_INSUFFICIENT_PRIORITY)
    
    ;; Calculate estimated delivery time based on method
    (let
      (
        (estimated-delivery (+ block-height
          (if (is-eq delivery-method "drone")
            u4  ;; 4 hours for drone delivery
            (if (is-eq delivery-method "helicopter")
              u8  ;; 8 hours for helicopter
              (if (is-eq delivery-method "express-truck")
                u24 ;; 24 hours for express truck
                u48 ;; 48 hours for standard expedited
              )
            )
          )
        ))
      )
      
      (map-set expedited-orders
        { order-id: order-id }
        {
          emergency-id: emergency-id,
          supplier-id: supplier-id,
          part-id: part-id,
          quantity: quantity,
          expedite-fee: expedite-fee,
          delivery-method: delivery-method,
          tracking-info: "",
          estimated-delivery: estimated-delivery,
          created-at: block-height,
          status: "processing"
        }
      )
      
      (map-set delivery-tracking
        { order-id: order-id }
        {
          current-location: "supplier-facility",
          delivery-status: "preparing",
          estimated-arrival: estimated-delivery,
          delivery-updates: (list),
          delivery-confirmation: false
        }
      )
      
      (var-set total-expedited-orders (+ (var-get total-expedited-orders) u1))
      (var-set next-order-id (+ order-id u1))
      
      (ok order-id)
    )
  )
)

;; Assign technician to emergency
(define-public (assign-technician (emergency-id uint) (technician principal))
  (let
    (
      (emergency-data (unwrap! (map-get? emergency-requests { emergency-id: emergency-id }) ERR_EMERGENCY_NOT_FOUND))
    )
    
    (asserts! (or
      (is-eq tx-sender (get requester emergency-data))
      (is-eq tx-sender CONTRACT_OWNER)
    ) ERR_NOT_AUTHORIZED)
    
    (map-set emergency-requests
      { emergency-id: emergency-id }
      (merge emergency-data {
        assigned-technician: (some technician),
        status: "assigned"
      })
    )
    
    (ok technician)
  )
)

;; Start repair process
(define-public (start-repair (emergency-id uint) (parts-received (list 10 (string-ascii 64))))
  (let
    (
      (emergency-data (unwrap! (map-get? emergency-requests { emergency-id: emergency-id }) ERR_EMERGENCY_NOT_FOUND))
    )
    
    (asserts! (is-some (get assigned-technician emergency-data)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq tx-sender (unwrap! (get assigned-technician emergency-data) ERR_NOT_AUTHORIZED)) ERR_NOT_AUTHORIZED)
    
    (map-set repair-coordination
      { emergency-id: emergency-id }
      {
        technician: tx-sender,
        parts-received: parts-received,
        repair-start-time: block-height,
        repair-end-time: u0,
        downtime-duration: u0,
        completion-status: "in-progress",
        quality-rating: u0,
        notes: ""
      }
    )
    
    (map-set emergency-requests
      { emergency-id: emergency-id }
      (merge emergency-data { status: "repairing" })
    )
    
    (ok true)
  )
)

;; Complete repair
(define-public (complete-repair (emergency-id uint) (quality-rating uint) (notes (string-ascii 512)))
  (let
    (
      (emergency-data (unwrap! (map-get? emergency-requests { emergency-id: emergency-id }) ERR_EMERGENCY_NOT_FOUND))
      (repair-data (unwrap! (map-get? repair-coordination { emergency-id: emergency-id }) ERR_ORDER_NOT_FOUND))
    )
    
    (asserts! (is-eq tx-sender (get technician repair-data)) ERR_NOT_AUTHORIZED)
    (asserts! (<= quality-rating u100) ERR_INVALID_PARAMETERS)
    
    (let
      (
        (repair-end-time block-height)
        (downtime-duration (- repair-end-time (get repair-start-time repair-data)))
        (total-response-time (- repair-end-time (get created-at emergency-data)))
      )
      
      (map-set repair-coordination
        { emergency-id: emergency-id }
        (merge repair-data {
          repair-end-time: repair-end-time,
          downtime-duration: downtime-duration,
          completion-status: "completed",
          quality-rating: quality-rating,
          notes: notes
        })
      )
      
      (map-set emergency-requests
        { emergency-id: emergency-id }
        (merge emergency-data { status: "completed" })
      )
      
      ;; Update metrics
      (let
        (
          (metrics-data (unwrap! (map-get? emergency-metrics { emergency-id: emergency-id }) ERR_EMERGENCY_NOT_FOUND))
          (efficiency-score (calculate-efficiency-score total-response-time downtime-duration quality-rating))
        )
        (map-set emergency-metrics
          { emergency-id: emergency-id }
          (merge metrics-data {
            repair-completion-time: total-response-time,
            total-downtime: downtime-duration,
            efficiency-score: efficiency-score
          })
        )
      )
      
      (var-set total-downtime-saved (+ (var-get total-downtime-saved) 
        (if (< downtime-duration (get estimated-downtime emergency-data))
          (- (get estimated-downtime emergency-data) downtime-duration)
          u0
        )
      ))
      
      (ok downtime-duration)
    )
  )
)

;; Update delivery status
(define-public (update-delivery-status (order-id uint) (current-location (string-ascii 128)) (delivery-status (string-ascii 32)) (update-note (string-ascii 256)))
  (let
    (
      (order-data (unwrap! (map-get? expedited-orders { order-id: order-id }) ERR_ORDER_NOT_FOUND))
      (tracking-data (unwrap! (map-get? delivery-tracking { order-id: order-id }) ERR_ORDER_NOT_FOUND))
    )
    
    (map-set delivery-tracking
      { order-id: order-id }
      (merge tracking-data {
        current-location: current-location,
        delivery-status: delivery-status,
        delivery-updates: (unwrap! (as-max-len? (append (get delivery-updates tracking-data) update-note) u5) ERR_INVALID_PARAMETERS)
      })
    )
    
    (if (is-eq delivery-status "delivered")
      (begin
        (map-set delivery-tracking
          { order-id: order-id }
          (merge tracking-data { delivery-confirmation: true })
        )
        (ok true)
      )
      (ok true)
    )
  )
)

;; Read-only Functions

;; Get emergency request
(define-read-only (get-emergency-request (emergency-id uint))
  (map-get? emergency-requests { emergency-id: emergency-id })
)

;; Get expedited order
(define-read-only (get-expedited-order (order-id uint))
  (map-get? expedited-orders { order-id: order-id })
)

;; Get repair coordination
(define-read-only (get-repair-coordination (emergency-id uint))
  (map-get? repair-coordination { emergency-id: emergency-id })
)

;; Get equipment registry
(define-read-only (get-equipment (equipment-id (string-ascii 64)))
  (map-get? equipment-registry { equipment-id: equipment-id })
)

;; Get emergency metrics
(define-read-only (get-emergency-metrics (emergency-id uint))
  (map-get? emergency-metrics { emergency-id: emergency-id })
)

;; Get delivery tracking
(define-read-only (get-delivery-tracking (order-id uint))
  (map-get? delivery-tracking { order-id: order-id })
)

;; Get coordination statistics
(define-read-only (get-coordination-stats)
  {
    total-emergencies: (var-get total-emergency-requests),
    total-expedited-orders: (var-get total-expedited-orders),
    total-downtime-saved: (var-get total-downtime-saved),
    next-emergency-id: (var-get next-emergency-id),
    next-order-id: (var-get next-order-id)
  }
)

;; Check emergency priority
(define-read-only (check-emergency-priority (emergency-id uint))
  (match (map-get? emergency-requests { emergency-id: emergency-id })
    emergency-data {
      priority-level: (get priority-level emergency-data),
      time-remaining: (if (> (get target-resolution emergency-data) block-height)
        (- (get target-resolution emergency-data) block-height)
        u0
      ),
      status: (get status emergency-data)
    }
    { priority-level: u0, time-remaining: u0, status: "not-found" }
  )
)

;; Get active emergencies by priority
(define-read-only (get-emergencies-by-priority (priority-level uint))
  ;; Simplified implementation - would use more complex filtering in production
  { matching-emergencies: u0, priority-level: priority-level }
)

;; Calculate downtime cost
(define-read-only (calculate-downtime-cost (equipment-id (string-ascii 64)) (downtime-hours uint))
  (match (map-get? equipment-registry { equipment-id: equipment-id })
    equipment-data (* (get downtime-cost-per-hour equipment-data) downtime-hours)
    u0
  )
)

;; Private Functions

;; Calculate efficiency score based on response time, downtime, and quality
(define-private (calculate-efficiency-score (response-time uint) (downtime uint) (quality uint))
  (let
    (
      (time-score (if (<= response-time u24) u40 (if (<= response-time u72) u30 u20)))
      (downtime-score (if (<= downtime u24) u40 (if (<= downtime u72) u30 u20)))
      (quality-score (/ (* quality u20) u100))
    )
    (+ time-score downtime-score quality-score)
  )
)

;; Determine delivery method based on urgency
(define-private (determine-delivery-method (priority-level uint) (distance uint))
  (if (is-eq priority-level PRIORITY_CRITICAL)
    (if (<= distance u100) "drone" "helicopter")
    (if (is-eq priority-level PRIORITY_HIGH)
      "express-truck"
      "standard"
    )
  )
)

