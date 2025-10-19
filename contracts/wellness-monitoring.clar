;; Wellness Monitoring Smart Contract
;; Provides privacy-preserving wellness monitoring for seniors through community check-ins,
;; emergency response coordination, and health trend tracking

;; Constants
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_INVALID_INPUT (err u202))
(define-constant ERR_ALREADY_EXISTS (err u203))
(define-constant ERR_EMERGENCY_ACTIVE (err u204))
(define-constant ERR_CHECK_IN_TOO_SOON (err u205))
(define-constant ERR_INVALID_MONITOR (err u206))
(define-constant CONTRACT_OWNER tx-sender)

;; Wellness status levels
(define-constant WELLNESS_EXCELLENT u5)
(define-constant WELLNESS_GOOD u4)
(define-constant WELLNESS_FAIR u3)
(define-constant WELLNESS_POOR u2)
(define-constant WELLNESS_EMERGENCY u1)

;; Emergency types
(define-constant EMERGENCY_MEDICAL u1)
(define-constant EMERGENCY_FALL u2)
(define-constant EMERGENCY_SAFETY u3)
(define-constant EMERGENCY_OTHER u4)

;; Check-in types
(define-constant CHECKIN_DAILY u1)
(define-constant CHECKIN_WEEKLY u2)
(define-constant CHECKIN_MONTHLY u3)
(define-constant CHECKIN_EMERGENCY u4)

;; Data structures
(define-map senior-profiles
    principal
    {
        name: (string-ascii 100),
        age: uint,
        address: (string-ascii 200),
        emergency-contacts: (list 5 (string-ascii 100)),
        medical-conditions: (string-ascii 300),
        medications: (string-ascii 300),
        preferred-checkin-frequency: uint,
        privacy-level: uint,
        active: bool
    }
)

(define-map community-monitors
    principal
    {
        name: (string-ascii 100),
        contact: (string-ascii 100),
        relationship: (string-ascii 50),
        monitoring-seniors: (list 20 principal),
        certified: bool,
        active: bool
    }
)

(define-map wellness-checkins
    uint
    {
        senior: principal,
        monitor: principal,
        wellness-level: uint,
        notes: (string-ascii 500),
        vital-signs: (optional {temperature: uint, blood-pressure: (string-ascii 20), heart-rate: uint}),
        checkin-type: uint,
        timestamp: uint,
        location: (string-ascii 100)
    }
)

(define-map health-trends
    {senior: principal, period: uint}
    {
        average-wellness: uint,
        checkin-count: uint,
        trend-direction: int,
        last-updated: uint,
        alerts-generated: uint
    }
)

(define-map emergency-alerts
    uint
    {
        senior: principal,
        emergency-type: uint,
        severity: uint,
        description: (string-ascii 500),
        location: (string-ascii 200),
        contacts-notified: (list 5 principal),
        response-time: uint,
        resolved: bool,
        created-at: uint,
        resolved-at: (optional uint)
    }
)

(define-map healthcare-providers
    principal
    {
        name: (string-ascii 100),
        specialty: (string-ascii 100),
        license-number: (string-ascii 50),
        contact: (string-ascii 100),
        patients: (list 100 principal),
        verified: bool
    }
)

(define-map monitoring-relationships
    {senior: principal, monitor: principal}
    {
        relationship-type: (string-ascii 50),
        permission-level: uint,
        start-date: uint,
        active: bool
    }
)

;; Data variables
(define-data-var next-checkin-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var emergency-response-time-limit uint u3600) ;; 1 hour in blocks
(define-data-var minimum-checkin-interval uint u144) ;; 1 day in blocks
(define-data-var wellness-alert-threshold uint u2) ;; Alert if below FAIR

;; Public functions - Senior profile management
(define-public (register-senior-profile (name (string-ascii 100))
                                       (age uint)
                                       (address (string-ascii 200))
                                       (emergency-contacts (list 5 (string-ascii 100)))
                                       (medical-conditions (string-ascii 300))
                                       (medications (string-ascii 300))
                                       (preferred-frequency uint)
                                       (privacy-level uint))
    (let ((caller tx-sender))
        (asserts! (is-none (map-get? senior-profiles caller)) ERR_ALREADY_EXISTS)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (asserts! (> age u0) ERR_INVALID_INPUT)
        (asserts! (> (len emergency-contacts) u0) ERR_INVALID_INPUT)
        (asserts! (and (>= privacy-level u1) (<= privacy-level u3)) ERR_INVALID_INPUT)
        (ok (map-set senior-profiles caller {
            name: name,
            age: age,
            address: address,
            emergency-contacts: emergency-contacts,
            medical-conditions: medical-conditions,
            medications: medications,
            preferred-checkin-frequency: preferred-frequency,
            privacy-level: privacy-level,
            active: true
        }))
    )
)

(define-public (update-senior-emergency-contacts (new-contacts (list 5 (string-ascii 100))))
    (let ((caller tx-sender)
          (profile-data (unwrap! (map-get? senior-profiles caller) ERR_NOT_FOUND)))
        (asserts! (> (len new-contacts) u0) ERR_INVALID_INPUT)
        (ok (map-set senior-profiles caller 
            (merge profile-data {emergency-contacts: new-contacts})
        ))
    )
)

;; Public functions - Community monitor management
(define-public (register-community-monitor (name (string-ascii 100))
                                          (contact (string-ascii 100))
                                          (relationship (string-ascii 50)))
    (let ((caller tx-sender))
        (asserts! (is-none (map-get? community-monitors caller)) ERR_ALREADY_EXISTS)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len contact) u0) ERR_INVALID_INPUT)
        (ok (map-set community-monitors caller {
            name: name,
            contact: contact,
            relationship: relationship,
            monitoring-seniors: (list),
            certified: false,
            active: true
        }))
    )
)

(define-public (establish-monitoring-relationship (senior-address principal)
                                                 (relationship-type (string-ascii 50))
                                                 (permission-level uint))
    (let ((caller tx-sender))
        (asserts! (is-some (map-get? community-monitors caller)) ERR_NOT_AUTHORIZED)
        (asserts! (is-some (map-get? senior-profiles senior-address)) ERR_NOT_FOUND)
        (asserts! (and (>= permission-level u1) (<= permission-level u3)) ERR_INVALID_INPUT)
        (ok (map-set monitoring-relationships {senior: senior-address, monitor: caller} {
            relationship-type: relationship-type,
            permission-level: permission-level,
            start-date: burn-block-height,
            active: true
        }))
    )
)

;; Public functions - Wellness check-ins
(define-public (record-wellness-checkin (senior-address principal)
                                       (wellness-level uint)
                                       (notes (string-ascii 500))
                                       (vital-signs (optional {temperature: uint, blood-pressure: (string-ascii 20), heart-rate: uint}))
                                       (checkin-type uint)
                                       (location (string-ascii 100)))
    (let ((caller tx-sender)
          (checkin-id (var-get next-checkin-id))
          (senior-profile (unwrap! (map-get? senior-profiles senior-address) ERR_NOT_FOUND))
          (monitor-relationship (unwrap! (map-get? monitoring-relationships {senior: senior-address, monitor: caller}) ERR_NOT_AUTHORIZED)))
        ;; Validate wellness level
        (asserts! (and (>= wellness-level u1) (<= wellness-level u5)) ERR_INVALID_INPUT)
        ;; Check if monitor is authorized
        (asserts! (get active monitor-relationship) ERR_NOT_AUTHORIZED)
        ;; Increment checkin ID
        (var-set next-checkin-id (+ checkin-id u1))
        ;; Record check-in
        (map-set wellness-checkins checkin-id {
            senior: senior-address,
            monitor: caller,
            wellness-level: wellness-level,
            notes: notes,
            vital-signs: vital-signs,
            checkin-type: checkin-type,
            timestamp: burn-block-height,
            location: location
        })
        ;; Update health trends
        (unwrap-panic (update-health-trends senior-address wellness-level))
        ;; Check for emergency conditions  
        (if (is-eq wellness-level WELLNESS_EMERGENCY)
            (begin
                (unwrap-panic (trigger-emergency-alert senior-address EMERGENCY_MEDICAL u5 notes location))
                (ok checkin-id)
            )
            (ok checkin-id)
        )
    )
)

;; Private function to update health trends
(define-private (update-health-trends (senior-address principal) (wellness-level uint))
    (let ((current-period (/ burn-block-height u1008)) ;; Weekly periods
          (existing-trend (map-get? health-trends {senior: senior-address, period: current-period})))
        (match existing-trend
            trend-data
                (let ((new-count (+ (get checkin-count trend-data) u1))
                      (new-average (/ (+ (* (get average-wellness trend-data) (get checkin-count trend-data)) wellness-level) new-count)))
                    (map-set health-trends {senior: senior-address, period: current-period}
                        (merge trend-data {
                            average-wellness: new-average,
                            checkin-count: new-count,
                            last-updated: burn-block-height
                        })
                    )
                )
            ;; Create new trend record
            (map-set health-trends {senior: senior-address, period: current-period} {
                average-wellness: wellness-level,
                checkin-count: u1,
                trend-direction: 0,
                last-updated: burn-block-height,
                alerts-generated: u0
            })
        )
        (ok true)
    )
)

;; Public functions - Emergency management
(define-public (trigger-emergency-alert (senior-address principal)
                                       (emergency-type uint)
                                       (severity uint)
                                       (description (string-ascii 500))
                                       (location (string-ascii 200)))
    (let ((caller tx-sender)
          (alert-id (var-get next-alert-id))
          (senior-profile (unwrap! (map-get? senior-profiles senior-address) ERR_NOT_FOUND)))
        ;; Validate emergency type
        (asserts! (and (>= emergency-type u1) (<= emergency-type u4)) ERR_INVALID_INPUT)
        ;; Validate severity
        (asserts! (and (>= severity u1) (<= severity u5)) ERR_INVALID_INPUT)
        ;; Increment alert ID
        (var-set next-alert-id (+ alert-id u1))
        ;; Create emergency alert
        (ok (map-set emergency-alerts alert-id {
            senior: senior-address,
            emergency-type: emergency-type,
            severity: severity,
            description: description,
            location: location,
            contacts-notified: (list),
            response-time: u0,
            resolved: false,
            created-at: burn-block-height,
            resolved-at: none
        }))
    )
)

(define-public (resolve-emergency-alert (alert-id uint))
    (let ((caller tx-sender)
          (alert-data (unwrap! (map-get? emergency-alerts alert-id) ERR_NOT_FOUND)))
        (asserts! (not (get resolved alert-data)) ERR_INVALID_INPUT)
        (ok (map-set emergency-alerts alert-id 
            (merge alert-data {
                resolved: true,
                resolved-at: (some burn-block-height),
                response-time: (- burn-block-height (get created-at alert-data))
            })
        ))
    )
)

;; Public functions - Healthcare provider integration
(define-public (register-healthcare-provider (name (string-ascii 100))
                                            (specialty (string-ascii 100))
                                            (license-number (string-ascii 50))
                                            (contact (string-ascii 100)))
    (let ((caller tx-sender))
        (asserts! (is-none (map-get? healthcare-providers caller)) ERR_ALREADY_EXISTS)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len license-number) u0) ERR_INVALID_INPUT)
        (ok (map-set healthcare-providers caller {
            name: name,
            specialty: specialty,
            license-number: license-number,
            contact: contact,
            patients: (list),
            verified: false
        }))
    )
)

(define-public (add-patient-to-provider (patient-address principal))
    (let ((caller tx-sender)
          (provider-data (unwrap! (map-get? healthcare-providers caller) ERR_NOT_AUTHORIZED)))
        (asserts! (is-some (map-get? senior-profiles patient-address)) ERR_NOT_FOUND)
        (asserts! (get verified provider-data) ERR_NOT_AUTHORIZED)
        (ok (map-set healthcare-providers caller 
            (merge provider-data {
                patients: (unwrap-panic (as-max-len? (append (get patients provider-data) patient-address) u100))
            })
        ))
    )
)

;; Read-only functions
(define-read-only (get-senior-profile (senior-address principal))
    (map-get? senior-profiles senior-address)
)

(define-read-only (get-community-monitor (monitor-address principal))
    (map-get? community-monitors monitor-address)
)

(define-read-only (get-wellness-checkin (checkin-id uint))
    (map-get? wellness-checkins checkin-id)
)

(define-read-only (get-health-trend (senior-address principal) (period uint))
    (map-get? health-trends {senior: senior-address, period: period})
)

(define-read-only (get-emergency-alert (alert-id uint))
    (map-get? emergency-alerts alert-id)
)

(define-read-only (get-healthcare-provider (provider-address principal))
    (map-get? healthcare-providers provider-address)
)

(define-read-only (get-monitoring-relationship (senior-address principal) (monitor-address principal))
    (map-get? monitoring-relationships {senior: senior-address, monitor: monitor-address})
)

(define-read-only (get-platform-wellness-stats)
    (ok {
        total-checkins: (- (var-get next-checkin-id) u1),
        total-alerts: (- (var-get next-alert-id) u1),
        response-time-limit: (var-get emergency-response-time-limit),
        wellness-threshold: (var-get wellness-alert-threshold)
    })
)

;; title: wellness-monitoring
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

