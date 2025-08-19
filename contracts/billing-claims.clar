;; Home Healthcare Billing and Claims Contract
;; Manages service billing, payments, and insurance claims processing

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-BILL-NOT-FOUND (err u401))
(define-constant ERR-BILL-EXISTS (err u402))
(define-constant ERR-INVALID-INPUT (err u403))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u404))
(define-constant ERR-CLAIM-NOT-FOUND (err u405))
(define-constant ERR-CLAIM-ALREADY-SUBMITTED (err u406))
(define-constant ERR-PAYMENT-NOT-FOUND (err u407))
(define-constant ERR-INVALID-AMOUNT (err u408))
(define-constant ERR-CLAIM-DENIED (err u409))
(define-constant ERR-BILL-ALREADY-PAID (err u410))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Service types
(define-constant SERVICE-NURSING-VISIT u1)
(define-constant SERVICE-MEDICATION-ADMIN u2)
(define-constant SERVICE-PHYSICAL-THERAPY u3)
(define-constant SERVICE-MENTAL-HEALTH u4)
(define-constant SERVICE-EMERGENCY-CARE u5)
(define-constant SERVICE-CONSULTATION u6)
(define-constant SERVICE-EQUIPMENT-RENTAL u7)

;; Bill status
(define-constant BILL-STATUS-PENDING u1)
(define-constant BILL-STATUS-PARTIAL-PAID u2)
(define-constant BILL-STATUS-PAID u3)
(define-constant BILL-STATUS-OVERDUE u4)
(define-constant BILL-STATUS-DISPUTED u5)

;; Claim status
(define-constant CLAIM-STATUS-DRAFT u1)
(define-constant CLAIM-STATUS-SUBMITTED u2)
(define-constant CLAIM-STATUS-PROCESSING u3)
(define-constant CLAIM-STATUS-APPROVED u4)
(define-constant CLAIM-STATUS-DENIED u5)
(define-constant CLAIM-STATUS-PAID u6)

;; Payment methods
(define-constant PAYMENT-CASH u1)
(define-constant PAYMENT-CARD u2)
(define-constant PAYMENT-INSURANCE u3)
(define-constant PAYMENT-BANK-TRANSFER u4)

;; Data structures
(define-map service-rates
  { service-type: uint }
  {
    base-rate: uint,
    unit: (string-ascii 20),
    description: (string-ascii 200),
    insurance-covered: bool,
    updated-by: principal,
    updated-date: uint
  }
)

(define-map bills
  { bill-id: uint }
  {
    patient-id: uint,
    visit-id: (optional uint),
    service-items: (list 20 { service-type: uint, quantity: uint, rate: uint, total: uint }),
    subtotal: uint,
    tax-amount: uint,
    discount-amount: uint,
    total-amount: uint,
    amount-paid: uint,
    amount-due: uint,
    bill-date: uint,
    due-date: uint,
    status: uint,
    created-by: principal,
    notes: (string-ascii 500)
  }
)

(define-map payments
  { payment-id: uint }
  {
    bill-id: uint,
    patient-id: uint,
    amount: uint,
    payment-method: uint,
    payment-date: uint,
    transaction-reference: (string-ascii 100),
    processed-by: principal,
    notes: (string-ascii 300),
    verified: bool
  }
)

(define-map insurance-claims
  { claim-id: uint }
  {
    bill-id: uint,
    patient-id: uint,
    insurance-provider: (string-ascii 100),
    policy-number: (string-ascii 50),
    claim-amount: uint,
    submitted-amount: uint,
    approved-amount: uint,
    claim-date: uint,
    submission-date: (optional uint),
    response-date: (optional uint),
    status: uint,
    denial-reason: (optional (string-ascii 300)),
    submitted-by: principal,
    claim-reference: (string-ascii 100)
  }
)

(define-map patient-insurance
  { patient-id: uint }
  {
    primary-provider: (string-ascii 100),
    primary-policy: (string-ascii 50),
    secondary-provider: (optional (string-ascii 100)),
    secondary-policy: (optional (string-ascii 50)),
    copay-amount: uint,
    deductible-remaining: uint,
    coverage-percentage: uint,
    active: bool,
    updated-by: principal,
    updated-date: uint
  }
)

(define-map billing-adjustments
  { adjustment-id: uint }
  {
    bill-id: uint,
    adjustment-type: (string-ascii 50),
    amount: uint,
    reason: (string-ascii 300),
    approved-by: principal,
    adjustment-date: uint,
    applied: bool
  }
)

(define-map financial-reports
  { report-id: uint }
  {
    report-type: (string-ascii 50),
    period-start: uint,
    period-end: uint,
    total-billed: uint,
    total-collected: uint,
    total-outstanding: uint,
    claims-submitted: uint,
    claims-paid: uint,
    generated-by: principal,
    generation-date: uint
  }
)

;; Counters
(define-data-var bill-counter uint u0)
(define-data-var payment-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var adjustment-counter uint u0)
(define-data-var report-counter uint u0)

;; Public functions

;; Set service rates
(define-public (set-service-rate
  (service-type uint)
  (base-rate uint)
  (unit (string-ascii 20))
  (description (string-ascii 200))
  (insurance-covered bool))
  (begin
    ;; Validate inputs
    (asserts! (and (>= service-type SERVICE-NURSING-VISIT) (<= service-type SERVICE-EQUIPMENT-RENTAL)) ERR-INVALID-INPUT)
    (asserts! (> base-rate u0) ERR-INVALID-INPUT)
    (asserts! (> (len unit) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)

    ;; Set service rate
    (map-set service-rates
      { service-type: service-type }
      {
        base-rate: base-rate,
        unit: unit,
        description: description,
        insurance-covered: insurance-covered,
        updated-by: tx-sender,
        updated-date: block-height
      }
    )

    (ok true)
  )
)

;; Create a bill
(define-public (create-bill
  (patient-id uint)
  (visit-id (optional uint))
  (service-items (list 20 { service-type: uint, quantity: uint, rate: uint, total: uint }))
  (tax-amount uint)
  (discount-amount uint)
  (due-date uint)
  (notes (string-ascii 500)))
  (let
    (
      (new-bill-id (+ (var-get bill-counter) u1))
      (subtotal (calculate-subtotal service-items))
      (total-amount (+ (- subtotal discount-amount) tax-amount))
    )
    ;; Validate inputs
    (asserts! (> (len service-items) u0) ERR-INVALID-INPUT)
    (asserts! (> due-date block-height) ERR-INVALID-INPUT)
    (asserts! (> subtotal u0) ERR-INVALID-INPUT)

    ;; Validate service items
    (asserts! (validate-service-items service-items) ERR-INVALID-INPUT)

    ;; Create bill
    (map-set bills
      { bill-id: new-bill-id }
      {
        patient-id: patient-id,
        visit-id: visit-id,
        service-items: service-items,
        subtotal: subtotal,
        tax-amount: tax-amount,
        discount-amount: discount-amount,
        total-amount: total-amount,
        amount-paid: u0,
        amount-due: total-amount,
        bill-date: block-height,
        due-date: due-date,
        status: BILL-STATUS-PENDING,
        created-by: tx-sender,
        notes: notes
      }
    )

    ;; Update counter
    (var-set bill-counter new-bill-id)

    (ok new-bill-id)
  )
)

;; Process payment
(define-public (process-payment
  (bill-id uint)
  (amount uint)
  (payment-method uint)
  (transaction-reference (string-ascii 100))
  (notes (string-ascii 300)))
  (let
    (
      (new-payment-id (+ (var-get payment-counter) u1))
      (bill-data (unwrap! (map-get? bills { bill-id: bill-id }) ERR-BILL-NOT-FOUND))
    )
    ;; Validate inputs
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= payment-method PAYMENT-CASH) (<= payment-method PAYMENT-BANK-TRANSFER)) ERR-INVALID-INPUT)
    (asserts! (<= amount (get amount-due bill-data)) ERR-INVALID-AMOUNT)

    ;; Record payment
    (map-set payments
      { payment-id: new-payment-id }
      {
        bill-id: bill-id,
        patient-id: (get patient-id bill-data),
        amount: amount,
        payment-method: payment-method,
        payment-date: block-height,
        transaction-reference: transaction-reference,
        processed-by: tx-sender,
        notes: notes,
        verified: true
      }
    )

    ;; Update bill status
    (let
      (
        (new-amount-paid (+ (get amount-paid bill-data) amount))
        (new-amount-due (- (get amount-due bill-data) amount))
        (new-status (if (is-eq new-amount-due u0)
                       BILL-STATUS-PAID
                       BILL-STATUS-PARTIAL-PAID))
      )
      (map-set bills
        { bill-id: bill-id }
        (merge bill-data {
          amount-paid: new-amount-paid,
          amount-due: new-amount-due,
          status: new-status
        })
      )
    )

    ;; Update counter
    (var-set payment-counter new-payment-id)

    (ok new-payment-id)
  )
)

;; Submit insurance claim
(define-public (submit-insurance-claim
  (bill-id uint)
  (insurance-provider (string-ascii 100))
  (policy-number (string-ascii 50))
  (claim-amount uint)
  (claim-reference (string-ascii 100)))
  (let
    (
      (new-claim-id (+ (var-get claim-counter) u1))
      (bill-data (unwrap! (map-get? bills { bill-id: bill-id }) ERR-BILL-NOT-FOUND))
    )
    ;; Validate inputs
    (asserts! (> (len insurance-provider) u0) ERR-INVALID-INPUT)
    (asserts! (> (len policy-number) u0) ERR-INVALID-INPUT)
    (asserts! (> claim-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= claim-amount (get total-amount bill-data)) ERR-INVALID-AMOUNT)

    ;; Create claim
    (map-set insurance-claims
      { claim-id: new-claim-id }
      {
        bill-id: bill-id,
        patient-id: (get patient-id bill-data),
        insurance-provider: insurance-provider,
        policy-number: policy-number,
        claim-amount: claim-amount,
        submitted-amount: claim-amount,
        approved-amount: u0,
        claim-date: block-height,
        submission-date: (some block-height),
        response-date: none,
        status: CLAIM-STATUS-SUBMITTED,
        denial-reason: none,
        submitted-by: tx-sender,
        claim-reference: claim-reference
      }
    )

    ;; Update counter
    (var-set claim-counter new-claim-id)

    (ok new-claim-id)
  )
)

;; Update claim status
(define-public (update-claim-status
  (claim-id uint)
  (new-status uint)
  (approved-amount uint)
  (denial-reason (optional (string-ascii 300))))
  (let
    (
      (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR-CLAIM-NOT-FOUND))
    )
    ;; Validate status
    (asserts! (and (>= new-status CLAIM-STATUS-DRAFT) (<= new-status CLAIM-STATUS-PAID)) ERR-INVALID-INPUT)

    ;; Update claim
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim-data {
        status: new-status,
        approved-amount: approved-amount,
        response-date: (some block-height),
        denial-reason: denial-reason
      })
    )

    ;; If approved, process as payment
    (if (and (is-eq new-status CLAIM-STATUS-APPROVED) (> approved-amount u0))
      (process-payment (get bill-id claim-data) approved-amount PAYMENT-INSURANCE
                      (get claim-reference claim-data) "Insurance payment")
      (ok u0)
    )
  )
)

;; Set patient insurance information
(define-public (set-patient-insurance
  (patient-id uint)
  (primary-provider (string-ascii 100))
  (primary-policy (string-ascii 50))
  (secondary-provider (optional (string-ascii 100)))
  (secondary-policy (optional (string-ascii 50)))
  (copay-amount uint)
  (deductible-remaining uint)
  (coverage-percentage uint))
  (begin
    ;; Validate inputs
    (asserts! (> (len primary-provider) u0) ERR-INVALID-INPUT)
    (asserts! (> (len primary-policy) u0) ERR-INVALID-INPUT)
    (asserts! (<= coverage-percentage u100) ERR-INVALID-INPUT)

    ;; Set insurance information
    (map-set patient-insurance
      { patient-id: patient-id }
      {
        primary-provider: primary-provider,
        primary-policy: primary-policy,
        secondary-provider: secondary-provider,
        secondary-policy: secondary-policy,
        copay-amount: copay-amount,
        deductible-remaining: deductible-remaining,
        coverage-percentage: coverage-percentage,
        active: true,
        updated-by: tx-sender,
        updated-date: block-height
      }
    )

    (ok true)
  )
)

;; Create billing adjustment
(define-public (create-adjustment
  (bill-id uint)
  (adjustment-type (string-ascii 50))
  (amount uint)
  (reason (string-ascii 300)))
  (let
    (
      (new-adjustment-id (+ (var-get adjustment-counter) u1))
    )
    ;; Verify bill exists
    (asserts! (is-some (map-get? bills { bill-id: bill-id })) ERR-BILL-NOT-FOUND)

    ;; Validate inputs
    (asserts! (> (len adjustment-type) u0) ERR-INVALID-INPUT)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> (len reason) u0) ERR-INVALID-INPUT)

    ;; Create adjustment
    (map-set billing-adjustments
      { adjustment-id: new-adjustment-id }
      {
        bill-id: bill-id,
        adjustment-type: adjustment-type,
        amount: amount,
        reason: reason,
        approved-by: tx-sender,
        adjustment-date: block-height,
        applied: false
      }
    )

    ;; Update counter
    (var-set adjustment-counter new-adjustment-id)

    (ok new-adjustment-id)
  )
)

;; Generate financial report
(define-public (generate-financial-report
  (report-type (string-ascii 50))
  (period-start uint)
  (period-end uint))
  (let
    (
      (new-report-id (+ (var-get report-counter) u1))
      (total-billed (calculate-period-billing period-start period-end))
      (total-collected (calculate-period-collections period-start period-end))
      (total-outstanding (- total-billed total-collected))
    )
    ;; Validate inputs
    (asserts! (> (len report-type) u0) ERR-INVALID-INPUT)
    (asserts! (< period-start period-end) ERR-INVALID-INPUT)

    ;; Generate report
    (map-set financial-reports
      { report-id: new-report-id }
      {
        report-type: report-type,
        period-start: period-start,
        period-end: period-end,
        total-billed: total-billed,
        total-collected: total-collected,
        total-outstanding: total-outstanding,
        claims-submitted: (count-period-claims period-start period-end),
        claims-paid: (count-paid-claims period-start period-end),
        generated-by: tx-sender,
        generation-date: block-height
      }
    )

    ;; Update counter
    (var-set report-counter new-report-id)

    (ok new-report-id)
  )
)

;; Read-only functions

;; Get bill details
(define-read-only (get-bill-details (bill-id uint))
  (map-get? bills { bill-id: bill-id })
)

;; Get payment details
(define-read-only (get-payment-details (payment-id uint))
  (map-get? payments { payment-id: payment-id })
)

;; Get claim details
(define-read-only (get-claim-details (claim-id uint))
  (map-get? insurance-claims { claim-id: claim-id })
)

;; Get patient insurance
(define-read-only (get-patient-insurance (patient-id uint))
  (map-get? patient-insurance { patient-id: patient-id })
)

;; Get service rate
(define-read-only (get-service-rate (service-type uint))
  (map-get? service-rates { service-type: service-type })
)

;; Get financial report
(define-read-only (get-financial-report (report-id uint))
  (map-get? financial-reports { report-id: report-id })
)

;; Helper functions

;; Calculate subtotal from service items
(define-read-only (calculate-subtotal (items (list 20 { service-type: uint, quantity: uint, rate: uint, total: uint })))
  (fold add-item-total items u0)
)

(define-read-only (add-item-total (item { service-type: uint, quantity: uint, rate: uint, total: uint }) (acc uint))
  (+ acc (get total item))
)

;; Validate service items
(define-read-only (validate-service-items (items (list 20 { service-type: uint, quantity: uint, rate: uint, total: uint })))
  (fold validate-single-item items true)
)

(define-read-only (validate-single-item (item { service-type: uint, quantity: uint, rate: uint, total: uint }) (valid bool))
  (and valid
       (and (>= (get service-type item) SERVICE-NURSING-VISIT)
            (<= (get service-type item) SERVICE-EQUIPMENT-RENTAL))
       (> (get quantity item) u0)
       (> (get rate item) u0)
       (is-eq (get total item) (* (get quantity item) (get rate item))))
)

;; Calculate period billing (simplified)
(define-read-only (calculate-period-billing (start uint) (end uint))
  ;; Simplified calculation - returns a fixed value
  ;; In practice, this would sum all bills created in the period
  u50000
)

;; Calculate period collections (simplified)
(define-read-only (calculate-period-collections (start uint) (end uint))
  ;; Simplified calculation - returns a fixed value
  ;; In practice, this would sum all payments received in the period
  u45000
)

;; Count period claims (simplified)
(define-read-only (count-period-claims (start uint) (end uint))
  ;; Simplified calculation - returns a fixed value
  ;; In practice, this would count all claims submitted in the period
  u25
)

;; Count paid claims (simplified)
(define-read-only (count-paid-claims (start uint) (end uint))
  ;; Simplified calculation - returns a fixed value
  ;; In practice, this would count all claims paid in the period
  u20
)

;; Get current counters (admin only)
(define-read-only (get-counters)
  (if (is-eq tx-sender CONTRACT-OWNER)
    (ok {
      bill-counter: (var-get bill-counter),
      payment-counter: (var-get payment-counter),
      claim-counter: (var-get claim-counter),
      adjustment-counter: (var-get adjustment-counter),
      report-counter: (var-get report-counter)
    })
    ERR-NOT-AUTHORIZED
  )
)
