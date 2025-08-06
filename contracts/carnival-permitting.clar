;; Carnival and Fair Permitting Contract
;; Issues permits for traveling carnivals and temporary events

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-PERMIT-NOT-FOUND (err u401))
(define-constant ERR-INVALID-INPUT (err u402))
(define-constant ERR-PERMIT-EXPIRED (err u403))
(define-constant ERR-LOCATION-OCCUPIED (err u404))

;; Data Variables
(define-data-var next-permit-id uint u1)
(define-data-var next-application-id uint u1)

;; Data Maps
(define-map permit-applications
  { application-id: uint }
  {
    applicant: principal,
    event-name: (string-ascii 100),
    event-type: (string-ascii 50),
    location: (string-ascii 200),
    start-date: uint,
    end-date: uint,
    expected-attendance: uint,
    number-of-rides: uint,
    safety-plan-submitted: bool,
    insurance-verified: bool,
    application-date: uint,
    status: (string-ascii 20)
  }
)

(define-map permits
  { permit-id: uint }
  {
    application-id: uint,
    permit-number: (string-ascii 50),
    issue-date: uint,
    valid-from: uint,
    valid-until: uint,
    location: (string-ascii 200),
    conditions: (string-ascii 500),
    fee-paid: uint,
    bond-amount: uint,
    status: (string-ascii 20)
  }
)

(define-map authorized-locations
  { location-hash: (buff 32) }
  {
    location-name: (string-ascii 200),
    max-capacity: uint,
    safety-requirements: (string-ascii 300),
    available: bool,
    last-event-end: uint
  }
)

(define-map permit-conditions
  { permit-id: uint, condition-id: uint }
  {
    condition-type: (string-ascii 50),
    description: (string-ascii 200),
    compliance-required: bool,
    verification-date: (optional uint),
    verified-by: (optional principal)
  }
)

(define-map location-bookings
  { location-hash: (buff 32), booking-date: uint }
  {
    permit-id: uint,
    event-name: (string-ascii 100),
    booking-status: (string-ascii 20)
  }
)

;; Public Functions

;; Submit permit application
(define-public (submit-application (event-name (string-ascii 100)) (event-type (string-ascii 50)) (location (string-ascii 200)) (start-date uint) (end-date uint) (expected-attendance uint) (number-of-rides uint))
  (let ((application-id (var-get next-application-id)))
    (asserts! (> (len event-name) u0) ERR-INVALID-INPUT)
    (asserts! (< start-date end-date) ERR-INVALID-INPUT)
    (asserts! (> expected-attendance u0) ERR-INVALID-INPUT)
    (asserts! (> end-date block-height) ERR-INVALID-INPUT)

    (map-set permit-applications
      { application-id: application-id }
      {
        applicant: tx-sender,
        event-name: event-name,
        event-type: event-type,
        location: location,
        start-date: start-date,
        end-date: end-date,
        expected-attendance: expected-attendance,
        number-of-rides: number-of-rides,
        safety-plan-submitted: false,
        insurance-verified: false,
        application-date: block-height,
        status: "submitted"
      }
    )

    (var-set next-application-id (+ application-id u1))
    (ok application-id)
  )
)

;; Authorize location for events
(define-public (authorize-location (location-name (string-ascii 200)) (max-capacity uint) (safety-requirements (string-ascii 300)))
  (let ((location-hash (keccak256 (unwrap-panic (to-consensus-buff? location-name)))))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> max-capacity u0) ERR-INVALID-INPUT)

    (map-set authorized-locations
      { location-hash: location-hash }
      {
        location-name: location-name,
        max-capacity: max-capacity,
        safety-requirements: safety-requirements,
        available: true,
        last-event-end: u0
      }
    )
    (ok true)
  )
)

;; Update application status
(define-public (update-application-status (application-id uint) (safety-plan-submitted bool) (insurance-verified bool))
  (let ((application-data (map-get? permit-applications { application-id: application-id })))
    (asserts! (is-some application-data) ERR-PERMIT-NOT-FOUND)
    (asserts! (is-eq tx-sender (get applicant (unwrap-panic application-data))) ERR-NOT-AUTHORIZED)

    (map-set permit-applications
      { application-id: application-id }
      (merge (unwrap-panic application-data) {
        safety-plan-submitted: safety-plan-submitted,
        insurance-verified: insurance-verified,
        status: (if (and safety-plan-submitted insurance-verified) "ready-for-review" "pending-documents")
      })
    )
    (ok true)
  )
)

;; Issue permit
(define-public (issue-permit (application-id uint) (permit-number (string-ascii 50)) (conditions (string-ascii 500)) (fee-paid uint) (bond-amount uint))
  (let (
    (permit-id (var-get next-permit-id))
    (application-data (map-get? permit-applications { application-id: application-id }))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some application-data) ERR-PERMIT-NOT-FOUND)

    (let ((app (unwrap-panic application-data)))
      (asserts! (and (get safety-plan-submitted app) (get insurance-verified app)) ERR-INVALID-INPUT)
      (asserts! (is-location-available (get location app) (get start-date app) (get end-date app)) ERR-LOCATION-OCCUPIED)

      (map-set permits
        { permit-id: permit-id }
        {
          application-id: application-id,
          permit-number: permit-number,
          issue-date: block-height,
          valid-from: (get start-date app),
          valid-until: (get end-date app),
          location: (get location app),
          conditions: conditions,
          fee-paid: fee-paid,
          bond-amount: bond-amount,
          status: "active"
        }
      )

      ;; Book the location
      (let ((location-hash (keccak256 (unwrap-panic (to-consensus-buff? (get location app))))))
        (map-set location-bookings
          { location-hash: location-hash, booking-date: (get start-date app) }
          {
            permit-id: permit-id,
            event-name: (get event-name app),
            booking-status: "confirmed"
          }
        )
      )

      ;; Update application status
      (map-set permit-applications
        { application-id: application-id }
        (merge app { status: "approved" })
      )

      (var-set next-permit-id (+ permit-id u1))
      (ok permit-id)
    )
  )
)

;; Add permit condition
(define-public (add-permit-condition (permit-id uint) (condition-id uint) (condition-type (string-ascii 50)) (description (string-ascii 200)) (compliance-required bool))
  (let ((permit-data (map-get? permits { permit-id: permit-id })))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some permit-data) ERR-PERMIT-NOT-FOUND)

    (map-set permit-conditions
      { permit-id: permit-id, condition-id: condition-id }
      {
        condition-type: condition-type,
        description: description,
        compliance-required: compliance-required,
        verification-date: none,
        verified-by: none
      }
    )
    (ok true)
  )
)

;; Verify condition compliance
(define-public (verify-condition (permit-id uint) (condition-id uint))
  (let ((condition-data (map-get? permit-conditions { permit-id: permit-id, condition-id: condition-id })))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some condition-data) ERR-PERMIT-NOT-FOUND)

    (map-set permit-conditions
      { permit-id: permit-id, condition-id: condition-id }
      (merge (unwrap-panic condition-data) {
        verification-date: (some block-height),
        verified-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-application (application-id uint))
  (map-get? permit-applications { application-id: application-id })
)

(define-read-only (get-permit (permit-id uint))
  (map-get? permits { permit-id: permit-id })
)

(define-read-only (get-location-info (location-name (string-ascii 200)))
  (let ((location-hash (keccak256 (unwrap-panic (to-consensus-buff? location-name)))))
    (map-get? authorized-locations { location-hash: location-hash })
  )
)

(define-read-only (is-permit-valid (permit-id uint))
  (match (map-get? permits { permit-id: permit-id })
    permit (and
      (is-eq (get status permit) "active")
      (>= block-height (get valid-from permit))
      (<= block-height (get valid-until permit))
    )
    false
  )
)

;; Private functions

(define-private (is-location-available (location (string-ascii 200)) (start-date uint) (end-date uint))
  ;; Simplified check - in practice would verify no overlapping bookings
  true
)
