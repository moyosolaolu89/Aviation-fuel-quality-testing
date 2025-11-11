;; Fuel Quality Manager Smart Contract
;; Manages fuel sample testing, contamination detection, and quality assurance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-failed-test (err u105))

;; Data Variables
(define-data-var sample-nonce uint u0)
(define-data-var test-nonce uint u0)
(define-data-var supplier-nonce uint u0)

;; Sample Status
(define-constant status-pending u0)
(define-constant status-testing u1)
(define-constant status-passed u2)
(define-constant status-failed u3)
(define-constant status-rejected u4)

;; Contamination Level
(define-constant contamination-none u0)
(define-constant contamination-trace u1)
(define-constant contamination-moderate u2)
(define-constant contamination-severe u3)

;; Data Maps

;; Fuel Samples
(define-map fuel-samples
  { sample-id: uint }
  {
    supplier-id: uint,
    batch-number: (string-ascii 100),
    collection-date: uint,
    collection-location: (string-ascii 200),
    fuel-type: (string-ascii 50),
    volume-liters: uint,
    status: uint,
    tested-by: (optional principal),
    test-date: (optional uint)
  }
)

;; Test Results
(define-map test-results
  { test-id: uint }
  {
    sample-id: uint,
    test-date: uint,
    tester: principal,
    specific-gravity: uint,
    flashpoint-celsius: uint,
    water-content-ppm: uint,
    particulate-matter-mgL: uint,
    contamination-level: uint,
    passed: bool,
    notes: (string-ascii 500)
  }
)

;; Suppliers
(define-map suppliers
  { supplier-id: uint }
  {
    supplier-name: (string-ascii 200),
    certification-number: (string-ascii 100),
    total-samples: uint,
    passed-samples: uint,
    failed-samples: uint,
    quality-score: uint,
    registration-date: uint
  }
)

;; Supplier Samples Index
(define-map supplier-samples
  { supplier-id: uint }
  { sample-ids: (list 500 uint) }
)

;; Sample Tests Index
(define-map sample-tests
  { sample-id: uint }
  { test-ids: (list 10 uint) }
)

;; Read-only functions

(define-read-only (get-fuel-sample (sample-id uint))
  (map-get? fuel-samples { sample-id: sample-id })
)

(define-read-only (get-test-result (test-id uint))
  (map-get? test-results { test-id: test-id })
)

(define-read-only (get-supplier (supplier-id uint))
  (map-get? suppliers { supplier-id: supplier-id })
)

(define-read-only (get-supplier-samples (supplier-id uint))
  (default-to
    { sample-ids: (list) }
    (map-get? supplier-samples { supplier-id: supplier-id })
  )
)

(define-read-only (get-sample-tests (sample-id uint))
  (default-to
    { test-ids: (list) }
    (map-get? sample-tests { sample-id: sample-id })
  )
)

;; Public functions

;; Register supplier
(define-public (register-supplier
  (supplier-name (string-ascii 200))
  (certification-number (string-ascii 100)))
  (let
    (
      (new-supplier-id (+ (var-get supplier-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set suppliers
      { supplier-id: new-supplier-id }
      {
        supplier-name: supplier-name,
        certification-number: certification-number,
        total-samples: u0,
        passed-samples: u0,
        failed-samples: u0,
        quality-score: u100,
        registration-date: stacks-block-height
      }
    )
    
    (var-set supplier-nonce new-supplier-id)
    (ok new-supplier-id)
  )
)

;; Collect fuel sample
(define-public (collect-fuel-sample
  (supplier-id uint)
  (batch-number (string-ascii 100))
  (collection-location (string-ascii 200))
  (fuel-type (string-ascii 50))
  (volume-liters uint))
  (let
    (
      (supplier (unwrap! (get-supplier supplier-id) err-not-found))
      (new-sample-id (+ (var-get sample-nonce) u1))
      (current-samples (get sample-ids (get-supplier-samples supplier-id)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> volume-liters u0) err-invalid-input)
    
    (map-set fuel-samples
      { sample-id: new-sample-id }
      {
        supplier-id: supplier-id,
        batch-number: batch-number,
        collection-date: stacks-block-height,
        collection-location: collection-location,
        fuel-type: fuel-type,
        volume-liters: volume-liters,
        status: status-pending,
        tested-by: none,
        test-date: none
      }
    )
    
    (map-set suppliers
      { supplier-id: supplier-id }
      (merge supplier {
        total-samples: (+ (get total-samples supplier) u1)
      })
    )
    
    (map-set supplier-samples
      { supplier-id: supplier-id }
      { sample-ids: (unwrap! (as-max-len? (append current-samples new-sample-id) u500) err-invalid-input) }
    )
    
    (var-set sample-nonce new-sample-id)
    (ok new-sample-id)
  )
)

;; Conduct test
(define-public (conduct-test
  (sample-id uint)
  (specific-gravity uint)
  (flashpoint-celsius uint)
  (water-content-ppm uint)
  (particulate-matter-mgL uint)
  (contamination-level uint)
  (notes (string-ascii 500)))
  (let
    (
      (sample (unwrap! (get-fuel-sample sample-id) err-not-found))
      (supplier (unwrap! (get-supplier (get supplier-id sample)) err-not-found))
      (new-test-id (+ (var-get test-nonce) u1))
      (current-tests (get test-ids (get-sample-tests sample-id)))
      (test-passed (and (<= water-content-ppm u50) (<= particulate-matter-mgL u1) (is-eq contamination-level contamination-none)))
      (new-status (if test-passed status-passed status-failed))
    )
    (asserts! (<= contamination-level contamination-severe) err-invalid-input)
    
    (map-set test-results
      { test-id: new-test-id }
      {
        sample-id: sample-id,
        test-date: stacks-block-height,
        tester: tx-sender,
        specific-gravity: specific-gravity,
        flashpoint-celsius: flashpoint-celsius,
        water-content-ppm: water-content-ppm,
        particulate-matter-mgL: particulate-matter-mgL,
        contamination-level: contamination-level,
        passed: test-passed,
        notes: notes
      }
    )
    
    (map-set fuel-samples
      { sample-id: sample-id }
      (merge sample {
        status: new-status,
        tested-by: (some tx-sender),
        test-date: (some stacks-block-height)
      })
    )
    
    (map-set suppliers
      { supplier-id: (get supplier-id sample) }
      (if test-passed
        (merge supplier {
          passed-samples: (+ (get passed-samples supplier) u1),
          quality-score: (if (< (get quality-score supplier) u100) (+ (get quality-score supplier) u1) u100)
        })
        (merge supplier {
          failed-samples: (+ (get failed-samples supplier) u1),
          quality-score: (if (> (get quality-score supplier) u5) (- (get quality-score supplier) u5) u0)
        })
      )
    )
    
    (map-set sample-tests
      { sample-id: sample-id }
      { test-ids: (unwrap! (as-max-len? (append current-tests new-test-id) u10) err-invalid-input) }
    )
    
    (var-set test-nonce new-test-id)
    (ok new-test-id)
  )
)

;; Reject sample
(define-public (reject-sample (sample-id uint))
  (let
    (
      (sample (unwrap! (get-fuel-sample sample-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set fuel-samples
      { sample-id: sample-id }
      (merge sample { status: status-rejected })
    )
    (ok true)
  )
)

;; Update sample status
(define-public (update-sample-status (sample-id uint) (new-status uint))
  (let
    (
      (sample (unwrap! (get-fuel-sample sample-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-status status-rejected) err-invalid-input)
    
    (map-set fuel-samples
      { sample-id: sample-id }
      (merge sample { status: new-status })
    )
    (ok true)
  )
)
