;; Safety Incident Reporting Contract
;; Tracks accidents and injuries at amusement parks

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-INCIDENT-NOT-FOUND (err u301))
(define-constant ERR-INVALID-INPUT (err u302))
(define-constant ERR-ALREADY-INVESTIGATED (err u303))

;; Data Variables
(define-data-var next-incident-id uint u1)
(define-data-var next-investigation-id uint u1)

;; Data Maps
(define-map incidents
  { incident-id: uint }
  {
    ride-id: uint,
    reporter: principal,
    incident-date: uint,
    incident-time: uint,
    severity-level: uint,
    injury-type: (string-ascii 100),
    description: (string-ascii 500),
    witnesses: uint,
    operator-on-duty: (optional uint),
    weather-conditions: (string-ascii 50),
    status: (string-ascii 20)
  }
)

(define-map investigations
  { investigation-id: uint }
  {
    incident-id: uint,
    investigator: principal,
    start-date: uint,
    completion-date: (optional uint),
    findings: (string-ascii 1000),
    root-cause: (string-ascii 200),
    corrective-actions: (string-ascii 500),
    preventive-measures: (string-ascii 500),
    status: (string-ascii 20)
  }
)

(define-map authorized-investigators
  { investigator: principal }
  {
    certification-level: uint,
    specializations: (list 5 (string-ascii 50)),
    active: bool
  }
)

(define-map incident-follow-ups
  { incident-id: uint, follow-up-date: uint }
  {
    follow-up-type: (string-ascii 50),
    responsible-party: principal,
    action-taken: (string-ascii 300),
    completion-status: (string-ascii 20),
    next-review-date: uint
  }
)

(define-map safety-statistics
  { period: uint } ;; block height representing period
  {
    total-incidents: uint,
    minor-incidents: uint,
    major-incidents: uint,
    critical-incidents: uint,
    total-injuries: uint,
    rides-involved: uint
  }
)

;; Public Functions

;; Report incident
(define-public (report-incident (ride-id uint) (severity-level uint) (injury-type (string-ascii 100)) (description (string-ascii 500)) (witnesses uint) (operator-on-duty (optional uint)) (weather-conditions (string-ascii 50)))
  (let ((incident-id (var-get next-incident-id)))
    (asserts! (and (>= severity-level u1) (<= severity-level u5)) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)

    (map-set incidents
      { incident-id: incident-id }
      {
        ride-id: ride-id,
        reporter: tx-sender,
        incident-date: block-height,
        incident-time: block-height, ;; Simplified - would use actual timestamp
        severity-level: severity-level,
        injury-type: injury-type,
        description: description,
        witnesses: witnesses,
        operator-on-duty: operator-on-duty,
        weather-conditions: weather-conditions,
        status: "reported"
      }
    )

    ;; Update statistics
    (update-safety-statistics severity-level)

    (var-set next-incident-id (+ incident-id u1))
    (ok incident-id)
  )
)

;; Authorize investigator
(define-public (authorize-investigator (investigator principal) (level uint) (specializations (list 5 (string-ascii 50))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= level u1) (<= level u3)) ERR-INVALID-INPUT)

    (map-set authorized-investigators
      { investigator: investigator }
      {
        certification-level: level,
        specializations: specializations,
        active: true
      }
    )
    (ok true)
  )
)

;; Start investigation
(define-public (start-investigation (incident-id uint))
  (let (
    (investigation-id (var-get next-investigation-id))
    (incident-data (map-get? incidents { incident-id: incident-id }))
    (investigator-auth (map-get? authorized-investigators { investigator: tx-sender }))
  )
    (asserts! (is-some incident-data) ERR-INCIDENT-NOT-FOUND)
    (asserts! (is-some investigator-auth) ERR-NOT-AUTHORIZED)
    (asserts! (get active (unwrap-panic investigator-auth)) ERR-NOT-AUTHORIZED)

    (map-set investigations
      { investigation-id: investigation-id }
      {
        incident-id: incident-id,
        investigator: tx-sender,
        start-date: block-height,
        completion-date: none,
        findings: "",
        root-cause: "",
        corrective-actions: "",
        preventive-measures: "",
        status: "in-progress"
      }
    )

    ;; Update incident status
    (map-set incidents
      { incident-id: incident-id }
      (merge (unwrap-panic incident-data) { status: "under-investigation" })
    )

    (var-set next-investigation-id (+ investigation-id u1))
    (ok investigation-id)
  )
)

;; Complete investigation
(define-public (complete-investigation (investigation-id uint) (findings (string-ascii 1000)) (root-cause (string-ascii 200)) (corrective-actions (string-ascii 500)) (preventive-measures (string-ascii 500)))
  (let ((investigation-data (map-get? investigations { investigation-id: investigation-id })))
    (asserts! (is-some investigation-data) ERR-INCIDENT-NOT-FOUND)
    (asserts! (is-eq tx-sender (get investigator (unwrap-panic investigation-data))) ERR-NOT-AUTHORIZED)
    (asserts! (> (len findings) u0) ERR-INVALID-INPUT)

    (map-set investigations
      { investigation-id: investigation-id }
      (merge (unwrap-panic investigation-data) {
        completion-date: (some block-height),
        findings: findings,
        root-cause: root-cause,
        corrective-actions: corrective-actions,
        preventive-measures: preventive-measures,
        status: "completed"
      })
    )

    ;; Update incident status
    (let ((incident-id (get incident-id (unwrap-panic investigation-data))))
      (match (map-get? incidents { incident-id: incident-id })
        incident-data (map-set incidents
          { incident-id: incident-id }
          (merge incident-data { status: "investigated" })
        )
        false
      )
    )

    (ok true)
  )
)

;; Add follow-up action
(define-public (add-follow-up (incident-id uint) (follow-up-type (string-ascii 50)) (action-taken (string-ascii 300)) (next-review-date uint))
  (let ((incident-data (map-get? incidents { incident-id: incident-id })))
    (asserts! (is-some incident-data) ERR-INCIDENT-NOT-FOUND)
    (asserts! (> (len action-taken) u0) ERR-INVALID-INPUT)

    (map-set incident-follow-ups
      { incident-id: incident-id, follow-up-date: block-height }
      {
        follow-up-type: follow-up-type,
        responsible-party: tx-sender,
        action-taken: action-taken,
        completion-status: "in-progress",
        next-review-date: next-review-date
      }
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

(define-read-only (get-investigation (investigation-id uint))
  (map-get? investigations { investigation-id: investigation-id })
)

(define-read-only (get-safety-statistics (period uint))
  (map-get? safety-statistics { period: period })
)

(define-read-only (get-incident-severity-count (severity uint))
  ;; Simplified - would count incidents by severity
  u0
)

;; Private functions

(define-private (update-safety-statistics (severity uint))
  (let ((current-period (/ block-height u1000))) ;; Group by ~1000 block periods
    (match (map-get? safety-statistics { period: current-period })
      stats (map-set safety-statistics
        { period: current-period }
        (merge stats {
          total-incidents: (+ (get total-incidents stats) u1),
          minor-incidents: (+ (get minor-incidents stats) (if (is-eq severity u1) u1 u0)),
          major-incidents: (+ (get major-incidents stats) (if (is-eq severity u3) u1 u0)),
          critical-incidents: (+ (get critical-incidents stats) (if (>= severity u4) u1 u0))
        })
      )
      (map-set safety-statistics
        { period: current-period }
        {
          total-incidents: u1,
          minor-incidents: (if (is-eq severity u1) u1 u0),
          major-incidents: (if (is-eq severity u3) u1 u0),
          critical-incidents: (if (>= severity u4) u1 u0),
          total-injuries: u1,
          rides-involved: u1
        }
      )
    )
  )
)
