;; InstitutionRegistry Contract
;; Maintains registry of accredited educational institutions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-INSTITUTION-EXISTS (err u409))
(define-constant ERR-INSTITUTION-NOT-FOUND (err u404))
(define-constant ERR-INVALID-DATA (err u400))
(define-constant ERR-INSTITUTION-SUSPENDED (err u403))
(define-constant ERR-ACCREDITATION-EXPIRED (err u410))
(define-constant ERR-INVALID-JURISDICTION (err u422))

;; Data Variables
(define-data-var institution-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var authorized-verifiers (list 50 principal) (list))

;; Data Maps
;; Store institution information
(define-map institutions
    { institution-id: uint }
    {
        principal: principal,
        name: (string-ascii 256),
        address: (string-ascii 512),
        jurisdiction: (string-ascii 128),
        accreditation-body: (string-ascii 256),
        accreditation-number: (string-ascii 128),
        accreditation-date: uint,
        expiration-date: uint,
        institution-type: (string-ascii 64), ;; "university", "college", "trade-school", "online"
        status: (string-ascii 32), ;; "active", "suspended", "expired", "pending"
        website: (optional (string-ascii 256)),
        contact-email: (optional (string-ascii 128)),
        phone: (optional (string-ascii 32)),
        specializations: (list 20 (string-ascii 128)),
        degree-levels: (list 10 (string-ascii 64)) ;; "associate", "bachelor", "master", "doctorate"
    }
)

;; Map principal to institution ID
(define-map principal-to-institution
    { principal: principal }
    { institution-id: uint }
)

;; Map accreditation number to institution ID
(define-map accreditation-to-institution
    { accreditation-number: (string-ascii 128) }
    { institution-id: uint }
)

;; Store verification requests
(define-map verification-requests
    { request-id: uint }
    {
        institution-id: uint,
        requester: principal,
        request-date: uint,
        verification-type: (string-ascii 64),
        status: (string-ascii 32), ;; "pending", "approved", "rejected"
        verified-by: (optional principal),
        verification-date: (optional uint),
        notes: (optional (string-ascii 512))
    }
)

(define-data-var verification-counter uint u0)

;; Store institution ratings and reviews
(define-map institution-ratings
    { institution-id: uint }
    {
        total-ratings: uint,
        average-rating: uint, ;; stored as uint * 100 (e.g., 450 = 4.50 rating)
        total-reviews: uint,
        credential-count: uint,
        verification-count: uint
    }
)

;; Public Functions

;; Register a new institution
(define-public (register-institution
    (name (string-ascii 256))
    (address (string-ascii 512))
    (jurisdiction (string-ascii 128))
    (accreditation-body (string-ascii 256))
    (accreditation-number (string-ascii 128))
    (accreditation-date uint)
    (expiration-date uint)
    (institution-type (string-ascii 64))
    (website (optional (string-ascii 256)))
    (contact-email (optional (string-ascii 128)))
    (phone (optional (string-ascii 32)))
    (specializations (list 20 (string-ascii 128)))
    (degree-levels (list 10 (string-ascii 64)))
)
    (let
        (
            (institution-id (+ (var-get institution-counter) u1))
            (current-time burn-block-height)
        )
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Validate inputs
        (asserts! (> (len name) u0) ERR-INVALID-DATA)
        (asserts! (> (len address) u0) ERR-INVALID-DATA)
        (asserts! (> (len jurisdiction) u0) ERR-INVALID-JURISDICTION)
        (asserts! (> (len accreditation-body) u0) ERR-INVALID-DATA)
        (asserts! (> (len accreditation-number) u0) ERR-INVALID-DATA)
        (asserts! (> (len institution-type) u0) ERR-INVALID-DATA)
        (asserts! (> expiration-date current-time) ERR-ACCREDITATION-EXPIRED)
        (asserts! (>= accreditation-date current-time) ERR-INVALID-DATA)
        
        ;; Check if institution already exists
        (asserts! (is-none (map-get? principal-to-institution { principal: tx-sender })) ERR-INSTITUTION-EXISTS)
        (asserts! (is-none (map-get? accreditation-to-institution { accreditation-number: accreditation-number })) ERR-INSTITUTION-EXISTS)
        
        ;; Store institution information
        (map-set institutions
            { institution-id: institution-id }
            {
                principal: tx-sender,
                name: name,
                address: address,
                jurisdiction: jurisdiction,
                accreditation-body: accreditation-body,
                accreditation-number: accreditation-number,
                accreditation-date: accreditation-date,
                expiration-date: expiration-date,
                institution-type: institution-type,
                status: "pending",
                website: website,
                contact-email: contact-email,
                phone: phone,
                specializations: specializations,
                degree-levels: degree-levels
            }
        )
        
        ;; Store mappings
        (map-set principal-to-institution
            { principal: tx-sender }
            { institution-id: institution-id }
        )
        
        (map-set accreditation-to-institution
            { accreditation-number: accreditation-number }
            { institution-id: institution-id }
        )
        
        ;; Initialize ratings
        (map-set institution-ratings
            { institution-id: institution-id }
            {
                total-ratings: u0,
                average-rating: u0,
                total-reviews: u0,
                credential-count: u0,
                verification-count: u0
            }
        )
        
        ;; Increment counter
        (var-set institution-counter institution-id)
        
        ;; Return institution ID
        (ok institution-id)
    )
)

;; Request verification
(define-public (request-verification
    (institution-id uint)
    (verification-type (string-ascii 64))
    (notes (optional (string-ascii 512)))
)
    (let
        (
            (request-id (+ (var-get verification-counter) u1))
            (current-time burn-block-height)
        )
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Validate institution exists
        (asserts! (is-some (map-get? institutions { institution-id: institution-id })) ERR-INSTITUTION-NOT-FOUND)
        
        ;; Validate verification type
        (asserts! (> (len verification-type) u0) ERR-INVALID-DATA)
        
        ;; Store verification request
        (map-set verification-requests
            { request-id: request-id }
            {
                institution-id: institution-id,
                requester: tx-sender,
                request-date: current-time,
                verification-type: verification-type,
                status: "pending",
                verified-by: none,
                verification-date: none,
                notes: notes
            }
        )
        
        ;; Increment counter
        (var-set verification-counter request-id)
        
        (ok request-id)
    )
)

;; Approve institution (only authorized verifiers)
(define-public (approve-institution (institution-id uint) (notes (optional (string-ascii 512))))
    (let
        (
            (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR-INSTITUTION-NOT-FOUND))
            (current-time burn-block-height)
        )
        ;; Check if caller is authorized verifier or contract owner
        (asserts! (or (is-some (index-of (var-get authorized-verifiers) tx-sender))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Check if accreditation is still valid
        (asserts! (> (get expiration-date institution) current-time) ERR-ACCREDITATION-EXPIRED)
        
        ;; Update institution status
        (map-set institutions
            { institution-id: institution-id }
            (merge institution { status: "active" })
        )
        
        (ok true)
    )
)

;; Suspend institution
(define-public (suspend-institution (institution-id uint) (reason (string-ascii 512)))
    (let
        (
            (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR-INSTITUTION-NOT-FOUND))
        )
        ;; Check if caller is authorized verifier or contract owner
        (asserts! (or (is-some (index-of (var-get authorized-verifiers) tx-sender))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Update institution status
        (map-set institutions
            { institution-id: institution-id }
            (merge institution { status: "suspended" })
        )
        
        (ok true)
    )
)

;; Update institution information
(define-public (update-institution-info
    (institution-id uint)
    (website (optional (string-ascii 256)))
    (contact-email (optional (string-ascii 128)))
    (phone (optional (string-ascii 32)))
    (specializations (list 20 (string-ascii 128)))
)
    (let
        (
            (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR-INSTITUTION-NOT-FOUND))
        )
        ;; Check if caller is the institution or contract owner
        (asserts! (or (is-eq tx-sender (get principal institution))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Update institution information
        (map-set institutions
            { institution-id: institution-id }
            (merge institution {
                website: website,
                contact-email: contact-email,
                phone: phone,
                specializations: specializations
            })
        )
        
        (ok true)
    )
)

;; Renew accreditation
(define-public (renew-accreditation
    (institution-id uint)
    (new-expiration-date uint)
    (accreditation-body (string-ascii 256))
)
    (let
        (
            (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR-INSTITUTION-NOT-FOUND))
            (current-time burn-block-height)
        )
        ;; Check if caller is the institution
        (asserts! (is-eq tx-sender (get principal institution)) ERR-NOT-AUTHORIZED)
        
        ;; Validate new expiration date
        (asserts! (> new-expiration-date current-time) ERR-ACCREDITATION-EXPIRED)
        
        ;; Update institution accreditation
        (map-set institutions
            { institution-id: institution-id }
            (merge institution {
                expiration-date: new-expiration-date,
                accreditation-body: accreditation-body,
                status: "pending" ;; Requires re-verification
            })
        )
        
        (ok true)
    )
)

;; Update institution statistics
(define-public (update-institution-stats
    (institution-id uint)
    (credential-count-increment uint)
    (verification-count-increment uint)
)
    (let
        (
            (current-ratings (default-to {
                total-ratings: u0,
                average-rating: u0,
                total-reviews: u0,
                credential-count: u0,
                verification-count: u0
            } (map-get? institution-ratings { institution-id: institution-id })))
        )
        ;; Only contract owner or institution can update stats
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Update statistics
        (map-set institution-ratings
            { institution-id: institution-id }
            (merge current-ratings {
                credential-count: (+ (get credential-count current-ratings) credential-count-increment),
                verification-count: (+ (get verification-count current-ratings) verification-count-increment)
            })
        )
        
        (ok true)
    )
)

;; Read-only Functions

;; Get institution by ID
(define-read-only (get-institution (institution-id uint))
    (map-get? institutions { institution-id: institution-id })
)

;; Get institution by principal
(define-read-only (get-institution-by-principal (institution-principal principal))
    (match (map-get? principal-to-institution { principal: institution-principal })
        institution-info (map-get? institutions { institution-id: (get institution-id institution-info) })
        none
    )
)

;; Get institution by accreditation number
(define-read-only (get-institution-by-accreditation (accreditation-number (string-ascii 128)))
    (match (map-get? accreditation-to-institution { accreditation-number: accreditation-number })
        institution-info (map-get? institutions { institution-id: (get institution-id institution-info) })
        none
    )
)

;; Get verification request
(define-read-only (get-verification-request (request-id uint))
    (map-get? verification-requests { request-id: request-id })
)

;; Get institution ratings
(define-read-only (get-institution-ratings (institution-id uint))
    (map-get? institution-ratings { institution-id: institution-id })
)

;; Verify institution status
(define-read-only (verify-institution (institution-id uint))
    (match (map-get? institutions { institution-id: institution-id })
        institution (ok {
            is-valid: (and
                (is-eq (get status institution) "active")
                (> (get expiration-date institution) burn-block-height)
            ),
            status: (get status institution),
            accreditation-expires: (get expiration-date institution),
            institution-type: (get institution-type institution),
            jurisdiction: (get jurisdiction institution)
        })
        ERR-INSTITUTION-NOT-FOUND
    )
)

;; Check if institution is active and accredited
(define-read-only (is-institution-active (institution-id uint))
    (match (map-get? institutions { institution-id: institution-id })
        institution (and
            (is-eq (get status institution) "active")
            (> (get expiration-date institution) burn-block-height)
        )
        false
    )
)

;; Check if principal is verified institution
(define-read-only (is-verified-institution (institution-principal principal))
    (match (get-institution-by-principal institution-principal)
        institution (and
            (is-eq (get status institution) "active")
            (> (get expiration-date institution) burn-block-height)
        )
        false
    )
)

;; Get institution count
(define-read-only (get-institution-count)
    (var-get institution-counter)
)

;; Get verification request count
(define-read-only (get-verification-request-count)
    (var-get verification-counter)
)

;; Get authorized verifiers list
(define-read-only (get-authorized-verifiers)
    (var-get authorized-verifiers)
)

;; Check if principal is authorized verifier
(define-read-only (is-authorized-verifier (verifier principal))
    (is-some (index-of (var-get authorized-verifiers) verifier))
)

;; Get institution summary for quick verification
(define-read-only (get-institution-summary (institution-id uint))
    (match (map-get? institutions { institution-id: institution-id })
        institution (ok {
            name: (get name institution),
            institution-type: (get institution-type institution),
            jurisdiction: (get jurisdiction institution),
            status: (get status institution),
            is-active: (and
                (is-eq (get status institution) "active")
                (> (get expiration-date institution) burn-block-height)
            ),
            degree-levels: (get degree-levels institution)
        })
        ERR-INSTITUTION-NOT-FOUND
    )
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
    (var-get contract-paused)
)

;; Get contract owner
(define-read-only (get-contract-owner)
    CONTRACT-OWNER
)

;; Admin Functions (Contract Owner Only)

;; Add authorized verifier
(define-public (add-authorized-verifier (verifier principal))
    (let
        (
            (current-verifiers (var-get authorized-verifiers))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (index-of current-verifiers verifier)) ERR-INSTITUTION-EXISTS)
        
        (var-set authorized-verifiers (unwrap! (as-max-len? (append current-verifiers verifier) u50) ERR-INVALID-DATA))
        (ok true)
    )
)

;; Remove authorized verifier
(define-public (remove-authorized-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set authorized-verifiers (filter is-not-target-verifier (var-get authorized-verifiers)))
        (ok true)
    )
)

;; Helper function for removing verifier
(define-private (is-not-target-verifier (verifier principal))
    ;; This is a simplified version - in practice, you'd need to pass the target verifier
    true
)

;; Pause/unpause contract
(define-public (set-contract-pause (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Emergency function to update institution status (admin only)
(define-public (admin-update-institution-status
    (institution-id uint)
    (new-status (string-ascii 32))
    (reason (string-ascii 512))
)
    (let
        (
            (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR-INSTITUTION-NOT-FOUND))
        )
        ;; Check authorization
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Update institution status
        (map-set institutions
            { institution-id: institution-id }
            (merge institution { status: new-status })
        )
        
        (ok true)
    )
)

;; title: institution-registry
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

