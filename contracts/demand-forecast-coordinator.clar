;; Demand Forecast Coordinator Smart Contract
;; AI-powered demand planning and coordination across supply chain logistics networks

;; Constants for contract administration
(define-constant contract-owner tx-sender)
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-insufficient-inventory (err u104))
(define-constant err-invalid-confidence (err u105))
(define-constant err-facility-not-found (err u106))
(define-constant err-transfer-limit (err u107))

;; Forecast status constants
(define-constant forecast-pending u1)
(define-constant forecast-active u2)
(define-constant forecast-expired u3)
(define-constant forecast-superseded u4)

;; Transfer status constants
(define-constant transfer-pending u1)
(define-constant transfer-in-transit u2)
(define-constant transfer-completed u3)
(define-constant transfer-cancelled u4)

;; Route status constants
(define-constant route-planned u1)
(define-constant route-active u2)
(define-constant route-completed u3)

;; Confidence level thresholds
(define-constant min-confidence u50)
(define-constant high-confidence u80)

;; Maximum transfers per facility
(define-constant max-transfers-per-facility u100)

;; Data variables for tracking IDs and statistics
(define-data-var forecast-id-nonce uint u0)
(define-data-var inventory-id-nonce uint u0)
(define-data-var transfer-id-nonce uint u0)
(define-data-var route-id-nonce uint u0)
(define-data-var facility-id-nonce uint u0)
(define-data-var total-forecasts uint u0)
(define-data-var total-inventory-moves uint u0)
(define-data-var total-transfers uint u0)
(define-data-var total-routes uint u0)

;; Demand forecasts registry
(define-map demand-forecasts
  { forecast-id: uint }
  {
    forecaster: principal,
    region-id: uint,
    product-id: uint,
    demand-estimate: uint,
    confidence-level: uint,
    forecast-period-start: uint,
    forecast-period-end: uint,
    status: uint,
    created-at: uint,
    accuracy-score: uint
  }
)

;; Facilities registry
(define-map facilities
  { facility-id: uint }
  {
    operator: principal,
    location-code: (string-ascii 50),
    facility-type: (string-ascii 50),
    capacity: uint,
    active: bool,
    registered-at: uint
  }
)

;; Inventory positions
(define-map inventory-positions
  { inventory-id: uint }
  {
    facility-id: uint,
    product-id: uint,
    quantity: uint,
    reserved-quantity: uint,
    last-updated: uint,
    reorder-point: uint
  }
)

;; Transfer orders
(define-map transfer-orders
  { transfer-id: uint }
  {
    from-facility: uint,
    to-facility: uint,
    product-id: uint,
    quantity: uint,
    status: uint,
    initiated-by: principal,
    initiated-at: uint,
    completed-at: uint,
    cost: uint
  }
)

;; Optimized routes
(define-map routes
  { route-id: uint }
  {
    origin-facility: uint,
    destination-region: uint,
    product-id: uint,
    quantity: uint,
    status: uint,
    estimated-cost: uint,
    actual-cost: uint,
    created-at: uint,
    completed-at: uint
  }
)

;; Facility inventory tracking
(define-map facility-inventory
  { facility-id: uint, product-id: uint }
  { inventory-id: uint }
)

;; Facility transfer tracking
(define-map facility-transfers
  { facility-id: uint, transfer-index: uint }
  { transfer-id: uint }
)

(define-map facility-transfer-count
  { facility-id: uint }
  { count: uint }
)

;; Region demand tracking
(define-map region-forecasts
  { region-id: uint, forecast-index: uint }
  { forecast-id: uint }
)

(define-map region-forecast-count
  { region-id: uint }
  { count: uint }
)

;; Facility performance stats
(define-map facility-stats
  { facility-id: uint }
  {
    total-transfers-in: uint,
    total-transfers-out: uint,
    total-routes-served: uint,
    total-volume-handled: uint
  }
)

;; Product demand stats
(define-map product-demand-stats
  { product-id: uint }
  {
    total-forecasted: uint,
    total-fulfilled: uint,
    average-confidence: uint,
    forecast-count: uint
  }
)

;; Private helper functions
(define-private (get-next-forecast-id)
  (let ((current-id (var-get forecast-id-nonce)))
    (var-set forecast-id-nonce (+ current-id u1))
    current-id
  )
)

(define-private (get-next-inventory-id)
  (let ((current-id (var-get inventory-id-nonce)))
    (var-set inventory-id-nonce (+ current-id u1))
    current-id
  )
)

(define-private (get-next-transfer-id)
  (let ((current-id (var-get transfer-id-nonce)))
    (var-set transfer-id-nonce (+ current-id u1))
    current-id
  )
)

(define-private (get-next-route-id)
  (let ((current-id (var-get route-id-nonce)))
    (var-set route-id-nonce (+ current-id u1))
    current-id
  )
)

(define-private (get-next-facility-id)
  (let ((current-id (var-get facility-id-nonce)))
    (var-set facility-id-nonce (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-confidence (confidence uint))
  (and (>= confidence min-confidence) (<= confidence u100))
)

;; Public functions

;; Register a new facility
(define-public (register-facility
  (location-code (string-ascii 50))
  (facility-type (string-ascii 50))
  (capacity uint))
  (let
    (
      (facility-id (get-next-facility-id))
    )
    (asserts! (> capacity u0) err-invalid-input)
    (map-set facilities
      { facility-id: facility-id }
      {
        operator: tx-sender,
        location-code: location-code,
        facility-type: facility-type,
        capacity: capacity,
        active: true,
        registered-at: stacks-block-height
      }
    )
    (ok facility-id)
  )
)

;; Submit demand forecast
(define-public (submit-forecast
  (region-id uint)
  (product-id uint)
  (demand-estimate uint)
  (confidence-level uint)
  (forecast-period-start uint)
  (forecast-period-end uint))
  (let
    (
      (forecast-id (get-next-forecast-id))
      (region-count (default-to { count: u0 } (map-get? region-forecast-count { region-id: region-id })))
      (product-stats (default-to
        { total-forecasted: u0, total-fulfilled: u0, average-confidence: u0, forecast-count: u0 }
        (map-get? product-demand-stats { product-id: product-id })
      ))
    )
    (asserts! (> demand-estimate u0) err-invalid-input)
    (asserts! (is-valid-confidence confidence-level) err-invalid-confidence)
    (asserts! (> forecast-period-end forecast-period-start) err-invalid-input)
    (map-set demand-forecasts
      { forecast-id: forecast-id }
      {
        forecaster: tx-sender,
        region-id: region-id,
        product-id: product-id,
        demand-estimate: demand-estimate,
        confidence-level: confidence-level,
        forecast-period-start: forecast-period-start,
        forecast-period-end: forecast-period-end,
        status: forecast-active,
        created-at: stacks-block-height,
        accuracy-score: u0
      }
    )
    (map-set region-forecasts
      { region-id: region-id, forecast-index: (get count region-count) }
      { forecast-id: forecast-id }
    )
    (map-set region-forecast-count
      { region-id: region-id }
      { count: (+ (get count region-count) u1) }
    )
    (map-set product-demand-stats
      { product-id: product-id }
      {
        total-forecasted: (+ (get total-forecasted product-stats) demand-estimate),
        total-fulfilled: (get total-fulfilled product-stats),
        average-confidence: (/ (+ (* (get average-confidence product-stats) (get forecast-count product-stats)) confidence-level)
                               (+ (get forecast-count product-stats) u1)),
        forecast-count: (+ (get forecast-count product-stats) u1)
      }
    )
    (var-set total-forecasts (+ (var-get total-forecasts) u1))
    (ok forecast-id)
  )
)

;; Position inventory at facility
(define-public (position-inventory
  (facility-id uint)
  (product-id uint)
  (quantity uint)
  (reorder-point uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (existing-inventory (map-get? facility-inventory { facility-id: facility-id, product-id: product-id }))
    )
    (asserts! (get active facility) err-invalid-input)
    (asserts! (> quantity u0) err-invalid-input)
    (match existing-inventory
      inventory-ref
        (let
          (
            (inv-id (get inventory-id inventory-ref))
            (current-inv (unwrap! (map-get? inventory-positions { inventory-id: inv-id }) err-not-found))
          )
          (map-set inventory-positions
            { inventory-id: inv-id }
            (merge current-inv
              {
                quantity: (+ (get quantity current-inv) quantity),
                last-updated: stacks-block-height,
                reorder-point: reorder-point
              }
            )
          )
          (ok inv-id)
        )
      (let
        (
          (inventory-id (get-next-inventory-id))
        )
        (map-set inventory-positions
          { inventory-id: inventory-id }
          {
            facility-id: facility-id,
            product-id: product-id,
            quantity: quantity,
            reserved-quantity: u0,
            last-updated: stacks-block-height,
            reorder-point: reorder-point
          }
        )
        (map-set facility-inventory
          { facility-id: facility-id, product-id: product-id }
          { inventory-id: inventory-id }
        )
        (var-set total-inventory-moves (+ (var-get total-inventory-moves) u1))
        (ok inventory-id)
      )
    )
  )
)

;; Create transfer order between facilities
(define-public (create-transfer
  (from-facility uint)
  (to-facility uint)
  (product-id uint)
  (quantity uint)
  (cost uint))
  (let
    (
      (transfer-id (get-next-transfer-id))
      (from-inv-ref (unwrap! (map-get? facility-inventory { facility-id: from-facility, product-id: product-id }) err-not-found))
      (from-inv (unwrap! (map-get? inventory-positions { inventory-id: (get inventory-id from-inv-ref) }) err-not-found))
      (transfer-count (default-to { count: u0 } (map-get? facility-transfer-count { facility-id: from-facility })))
      (from-stats (default-to
        { total-transfers-in: u0, total-transfers-out: u0, total-routes-served: u0, total-volume-handled: u0 }
        (map-get? facility-stats { facility-id: from-facility })
      ))
      (to-stats (default-to
        { total-transfers-in: u0, total-transfers-out: u0, total-routes-served: u0, total-volume-handled: u0 }
        (map-get? facility-stats { facility-id: to-facility })
      ))
    )
    (asserts! (>= (- (get quantity from-inv) (get reserved-quantity from-inv)) quantity) err-insufficient-inventory)
    (asserts! (< (get count transfer-count) max-transfers-per-facility) err-transfer-limit)
    (map-set transfer-orders
      { transfer-id: transfer-id }
      {
        from-facility: from-facility,
        to-facility: to-facility,
        product-id: product-id,
        quantity: quantity,
        status: transfer-pending,
        initiated-by: tx-sender,
        initiated-at: stacks-block-height,
        completed-at: u0,
        cost: cost
      }
    )
    (map-set inventory-positions
      { inventory-id: (get inventory-id from-inv-ref) }
      (merge from-inv { reserved-quantity: (+ (get reserved-quantity from-inv) quantity) })
    )
    (map-set facility-transfers
      { facility-id: from-facility, transfer-index: (get count transfer-count) }
      { transfer-id: transfer-id }
    )
    (map-set facility-transfer-count
      { facility-id: from-facility }
      { count: (+ (get count transfer-count) u1) }
    )
    (map-set facility-stats
      { facility-id: from-facility }
      (merge from-stats
        {
          total-transfers-out: (+ (get total-transfers-out from-stats) u1),
          total-volume-handled: (+ (get total-volume-handled from-stats) quantity)
        }
      )
    )
    (map-set facility-stats
      { facility-id: to-facility }
      (merge to-stats { total-transfers-in: (+ (get total-transfers-in to-stats) u1) })
    )
    (var-set total-transfers (+ (var-get total-transfers) u1))
    (ok transfer-id)
  )
)

;; Complete transfer
(define-public (complete-transfer (transfer-id uint))
  (let
    (
      (transfer (unwrap! (map-get? transfer-orders { transfer-id: transfer-id }) err-not-found))
      (from-inv-ref (unwrap! (map-get? facility-inventory
        { facility-id: (get from-facility transfer), product-id: (get product-id transfer) })
        err-not-found))
      (from-inv (unwrap! (map-get? inventory-positions { inventory-id: (get inventory-id from-inv-ref) }) err-not-found))
    )
    (asserts! (is-eq (get status transfer) transfer-pending) err-invalid-input)
    (map-set transfer-orders
      { transfer-id: transfer-id }
      (merge transfer
        {
          status: transfer-completed,
          completed-at: stacks-block-height
        }
      )
    )
    (map-set inventory-positions
      { inventory-id: (get inventory-id from-inv-ref) }
      (merge from-inv
        {
          quantity: (- (get quantity from-inv) (get quantity transfer)),
          reserved-quantity: (- (get reserved-quantity from-inv) (get quantity transfer))
        }
      )
    )
    (try! (position-inventory (get to-facility transfer) (get product-id transfer) (get quantity transfer) u0))
    (ok true)
  )
)

;; Optimize and create route
(define-public (optimize-route
  (origin-facility uint)
  (destination-region uint)
  (product-id uint)
  (quantity uint)
  (estimated-cost uint))
  (let
    (
      (route-id (get-next-route-id))
      (facility (unwrap! (map-get? facilities { facility-id: origin-facility }) err-facility-not-found))
    )
    (asserts! (get active facility) err-invalid-input)
    (asserts! (> quantity u0) err-invalid-input)
    (map-set routes
      { route-id: route-id }
      {
        origin-facility: origin-facility,
        destination-region: destination-region,
        product-id: product-id,
        quantity: quantity,
        status: route-planned,
        estimated-cost: estimated-cost,
        actual-cost: u0,
        created-at: stacks-block-height,
        completed-at: u0
      }
    )
    (var-set total-routes (+ (var-get total-routes) u1))
    (ok route-id)
  )
)

;; Complete route
(define-public (complete-route (route-id uint) (actual-cost uint))
  (let
    (
      (route (unwrap! (map-get? routes { route-id: route-id }) err-not-found))
      (facility-stats-data (default-to
        { total-transfers-in: u0, total-transfers-out: u0, total-routes-served: u0, total-volume-handled: u0 }
        (map-get? facility-stats { facility-id: (get origin-facility route) })
      ))
    )
    (asserts! (is-eq (get status route) route-planned) err-invalid-input)
    (map-set routes
      { route-id: route-id }
      (merge route
        {
          status: route-completed,
          actual-cost: actual-cost,
          completed-at: stacks-block-height
        }
      )
    )
    (map-set facility-stats
      { facility-id: (get origin-facility route) }
      (merge facility-stats-data { total-routes-served: (+ (get total-routes-served facility-stats-data) u1) })
    )
    (ok true)
  )
)

;; Update forecast accuracy
(define-public (update-forecast-accuracy (forecast-id uint) (accuracy-score uint))
  (let
    (
      (forecast (unwrap! (map-get? demand-forecasts { forecast-id: forecast-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get forecaster forecast)) err-unauthorized)
    (asserts! (<= accuracy-score u100) err-invalid-input)
    (map-set demand-forecasts
      { forecast-id: forecast-id }
      (merge forecast { accuracy-score: accuracy-score })
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-forecast (forecast-id uint))
  (map-get? demand-forecasts { forecast-id: forecast-id })
)

(define-read-only (get-facility (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

(define-read-only (get-inventory (inventory-id uint))
  (map-get? inventory-positions { inventory-id: inventory-id })
)

(define-read-only (get-transfer (transfer-id uint))
  (map-get? transfer-orders { transfer-id: transfer-id })
)

(define-read-only (get-route (route-id uint))
  (map-get? routes { route-id: route-id })
)

(define-read-only (get-facility-inventory-id (facility-id uint) (product-id uint))
  (map-get? facility-inventory { facility-id: facility-id, product-id: product-id })
)

(define-read-only (get-region-forecast (region-id uint) (forecast-index uint))
  (map-get? region-forecasts { region-id: region-id, forecast-index: forecast-index })
)

(define-read-only (get-facility-transfer (facility-id uint) (transfer-index uint))
  (map-get? facility-transfers { facility-id: facility-id, transfer-index: transfer-index })
)

(define-read-only (get-facility-stats (facility-id uint))
  (map-get? facility-stats { facility-id: facility-id })
)

(define-read-only (get-product-stats (product-id uint))
  (map-get? product-demand-stats { product-id: product-id })
)

(define-read-only (get-platform-stats)
  {
    total-forecasts: (var-get total-forecasts),
    total-inventory-moves: (var-get total-inventory-moves),
    total-transfers: (var-get total-transfers),
    total-routes: (var-get total-routes)
  }
)
