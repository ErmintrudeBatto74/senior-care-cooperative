;; Care Coordination Smart Contract
;; Coordinates care services among community members including transportation,
;; meal preparation, companionship, and basic healthcare support

;; Constants
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_INPUT (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_SERVICE_NOT_AVAILABLE (err u104))
(define-constant ERR_INSUFFICIENT_RATING (err u105))
(define-constant ERR_ALREADY_ASSIGNED (err u106))
(define-constant CONTRACT_OWNER tx-sender)

;; Service types
(define-constant SERVICE_TRANSPORTATION u1)
(define-constant SERVICE_MEAL_PREP u2)
(define-constant SERVICE_COMPANIONSHIP u3)
(define-constant SERVICE_HEALTHCARE u4)

;; Service status
(define-constant STATUS_REQUESTED u1)
(define-constant STATUS_ASSIGNED u2)
(define-constant STATUS_IN_PROGRESS u3)
(define-constant STATUS_COMPLETED u4)
(define-constant STATUS_CANCELLED u5)

;; Data structures
(define-map volunteers
    principal
    {
        name: (string-ascii 100),
        contact: (string-ascii 100),
        services: (list 10 uint),
        rating: uint,
        total-services: uint,
        active: bool
    }
)

(define-map care-recipients
    principal
    {
        name: (string-ascii 100),
        emergency-contact: (string-ascii 100),
        medical-info: (string-ascii 200),
        preferences: (string-ascii 200),
        active: bool
    }
)

(define-map service-requests
    uint
    {
        recipient: principal,
        volunteer: (optional principal),
        service-type: uint,
        description: (string-ascii 500),
        urgency: uint,
        scheduled-time: uint,
        status: uint,
        created-at: uint,
        location: (string-ascii 200)
    }
)

(define-map service-ratings
    uint
    {
        request-id: uint,
        rating: uint,
        feedback: (string-ascii 300),
        rated-by: principal,
        rated-at: uint
    }
)

(define-map volunteer-availability
    {volunteer: principal, date: uint}
    {
        available: bool,
        time-slots: (list 24 uint)
    }
)

;; Data variables
(define-data-var next-request-id uint u1)
(define-data-var next-rating-id uint u1)
(define-data-var platform-fee uint u5) ;; 5% platform fee
(define-data-var minimum-volunteer-rating uint u300) ;; out of 500

;; Public functions - Volunteer management
(define-public (register-volunteer (name (string-ascii 100)) 
                                 (contact (string-ascii 100)) 
                                 (services (list 10 uint)))
    (let ((caller tx-sender))
        (asserts! (is-none (map-get? volunteers caller)) ERR_ALREADY_EXISTS)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len contact) u0) ERR_INVALID_INPUT)
        (asserts! (> (len services) u0) ERR_INVALID_INPUT)
        (ok (map-set volunteers caller {
            name: name,
            contact: contact,
            services: services,
            rating: u400, ;; Starting rating
            total-services: u0,
            active: true
        }))
    )
)

(define-public (update-volunteer-services (services (list 10 uint)))
    (let ((caller tx-sender)
          (volunteer-data (unwrap! (map-get? volunteers caller) ERR_NOT_FOUND)))
        (asserts! (> (len services) u0) ERR_INVALID_INPUT)
        (ok (map-set volunteers caller 
            (merge volunteer-data {services: services})
        ))
    )
)

(define-public (set-volunteer-availability (date uint) (time-slots (list 24 uint)))
    (let ((caller tx-sender))
        (asserts! (is-some (map-get? volunteers caller)) ERR_NOT_AUTHORIZED)
        (asserts! (> date burn-block-height) ERR_INVALID_INPUT)
        (ok (map-set volunteer-availability {volunteer: caller, date: date} {
            available: true,
            time-slots: time-slots
        }))
    )
)

;; Public functions - Care recipient management
(define-public (register-care-recipient (name (string-ascii 100))
                                       (emergency-contact (string-ascii 100))
                                       (medical-info (string-ascii 200))
                                       (preferences (string-ascii 200)))
    (let ((caller tx-sender))
        (asserts! (is-none (map-get? care-recipients caller)) ERR_ALREADY_EXISTS)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len emergency-contact) u0) ERR_INVALID_INPUT)
        (ok (map-set care-recipients caller {
            name: name,
            emergency-contact: emergency-contact,
            medical-info: medical-info,
            preferences: preferences,
            active: true
        }))
    )
)

(define-public (update-care-recipient-info (emergency-contact (string-ascii 100))
                                          (medical-info (string-ascii 200))
                                          (preferences (string-ascii 200)))
    (let ((caller tx-sender)
          (recipient-data (unwrap! (map-get? care-recipients caller) ERR_NOT_FOUND)))
        (ok (map-set care-recipients caller 
            (merge recipient-data {
                emergency-contact: emergency-contact,
                medical-info: medical-info,
                preferences: preferences
            })
        ))
    )
)

;; Public functions - Service request management
(define-public (create-service-request (service-type uint)
                                     (description (string-ascii 500))
                                     (urgency uint)
                                     (scheduled-time uint)
                                     (location (string-ascii 200)))
    (let ((caller tx-sender)
          (request-id (var-get next-request-id)))
        (asserts! (is-some (map-get? care-recipients caller)) ERR_NOT_AUTHORIZED)
        (asserts! (or (is-eq service-type SERVICE_TRANSPORTATION)
                     (or (is-eq service-type SERVICE_MEAL_PREP)
                         (or (is-eq service-type SERVICE_COMPANIONSHIP)
                             (is-eq service-type SERVICE_HEALTHCARE))))
                 ERR_INVALID_INPUT)
        (asserts! (> urgency u0) ERR_INVALID_INPUT)
        (asserts! (> scheduled-time burn-block-height) ERR_INVALID_INPUT)
        (var-set next-request-id (+ request-id u1))
        (ok (map-set service-requests request-id {
            recipient: caller,
            volunteer: none,
            service-type: service-type,
            description: description,
            urgency: urgency,
            scheduled-time: scheduled-time,
            status: STATUS_REQUESTED,
            created-at: burn-block-height,
            location: location
        }))
    )
)

(define-public (assign-volunteer-to-request (request-id uint))
    (let ((caller tx-sender)
          (request-data (unwrap! (map-get? service-requests request-id) ERR_NOT_FOUND))
          (volunteer-data (unwrap! (map-get? volunteers caller) ERR_NOT_AUTHORIZED)))
        (asserts! (is-eq (get status request-data) STATUS_REQUESTED) ERR_ALREADY_ASSIGNED)
        (asserts! (get active volunteer-data) ERR_NOT_AUTHORIZED)
        (asserts! (>= (get rating volunteer-data) (var-get minimum-volunteer-rating)) ERR_INSUFFICIENT_RATING)
        ;; Check if volunteer offers the requested service
        (asserts! (is-some (index-of (get services volunteer-data) (get service-type request-data))) ERR_SERVICE_NOT_AVAILABLE)
        (ok (map-set service-requests request-id 
            (merge request-data {
                volunteer: (some caller),
                status: STATUS_ASSIGNED
            })
        ))
    )
)

(define-public (start-service (request-id uint))
    (let ((caller tx-sender)
          (request-data (unwrap! (map-get? service-requests request-id) ERR_NOT_FOUND)))
        (asserts! (is-eq (some caller) (get volunteer request-data)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status request-data) STATUS_ASSIGNED) ERR_INVALID_INPUT)
        (ok (map-set service-requests request-id 
            (merge request-data {status: STATUS_IN_PROGRESS})
        ))
    )
)

(define-public (complete-service (request-id uint))
    (let ((caller tx-sender)
          (request-data (unwrap! (map-get? service-requests request-id) ERR_NOT_FOUND)))
        (asserts! (is-eq (some caller) (get volunteer request-data)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status request-data) STATUS_IN_PROGRESS) ERR_INVALID_INPUT)
        ;; Update volunteer's total services count
        (match (get volunteer request-data)
            volunteer-principal 
                (match (map-get? volunteers volunteer-principal)
                    volunteer-data 
                        (map-set volunteers volunteer-principal 
                            (merge volunteer-data {
                                total-services: (+ (get total-services volunteer-data) u1)
                            })
                        )
                    false
                )
            false
        )
        (ok (map-set service-requests request-id 
            (merge request-data {status: STATUS_COMPLETED})
        ))
    )
)

;; Public functions - Rating system
(define-public (rate-service (request-id uint) (rating uint) (feedback (string-ascii 300)))
    (let ((caller tx-sender)
          (request-data (unwrap! (map-get? service-requests request-id) ERR_NOT_FOUND))
          (rating-id (var-get next-rating-id)))
        (asserts! (is-eq caller (get recipient request-data)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status request-data) STATUS_COMPLETED) ERR_INVALID_INPUT)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_INPUT)
        (var-set next-rating-id (+ rating-id u1))
        ;; Store rating
        (map-set service-ratings rating-id {
            request-id: request-id,
            rating: rating,
            feedback: feedback,
            rated-by: caller,
            rated-at: burn-block-height
        })
        ;; Update volunteer rating
        (match (get volunteer request-data)
            volunteer-principal
                (match (map-get? volunteers volunteer-principal)
                    volunteer-data
                        (let ((current-rating (get rating volunteer-data))
                              (total-services (get total-services volunteer-data))
                              (new-rating (if (> total-services u0)
                                           (/ (+ (* current-rating total-services) (* rating u100)) 
                                              (+ total-services u1))
                                           (* rating u100))))
                            (map-set volunteers volunteer-principal
                                (merge volunteer-data {rating: new-rating})
                            )
                        )
                    false
                )
            false
        )
        (ok rating-id)
    )
)

;; Read-only functions
(define-read-only (get-volunteer (volunteer-address principal))
    (map-get? volunteers volunteer-address)
)

(define-read-only (get-care-recipient (recipient-address principal))
    (map-get? care-recipients recipient-address)
)

(define-read-only (get-service-request (request-id uint))
    (map-get? service-requests request-id)
)

(define-read-only (get-service-rating (rating-id uint))
    (map-get? service-ratings rating-id)
)

(define-read-only (get-volunteer-availability (volunteer-address principal) (date uint))
    (map-get? volunteer-availability {volunteer: volunteer-address, date: date})
)

(define-read-only (get-platform-stats)
    (ok {
        total-requests: (- (var-get next-request-id) u1),
        total-ratings: (- (var-get next-rating-id) u1),
        platform-fee: (var-get platform-fee),
        minimum-rating: (var-get minimum-volunteer-rating)
    })
)

;; title: care-coordination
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

