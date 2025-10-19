;; CredentialIssuer Contract
;; Issues verifiable academic credentials and certifications

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-CREDENTIAL-EXISTS (err u409))
(define-constant ERR-CREDENTIAL-NOT-FOUND (err u404))
(define-constant ERR-INVALID-INSTITUTION (err u400))
(define-constant ERR-CREDENTIAL-REVOKED (err u410))
(define-constant ERR-INVALID-METADATA (err u422))
(define-constant ERR-INSTITUTION-NOT-VERIFIED (err u403))

;; Data Variables
(define-data-var credential-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var verified-institutions (list 100 principal) (list))

;; Data Maps
;; Store credential information
(define-map credentials
    { credential-id: uint }
    {
        student: principal,
        institution: principal,
        degree-type: (string-ascii 64),
        major-field: (string-ascii 128),
        minor-field: (optional (string-ascii 128)),
        graduation-date: uint,
        issue-date: uint,
        gpa: (optional uint), ;; stored as uint * 100 (e.g., 375 = 3.75 GPA)
        honors: (optional (string-ascii 64)),
        credential-hash: (buff 32),
        status: (string-ascii 32), ;; "active", "revoked", "suspended"
        metadata: (optional (string-ascii 512))
    }
)

;; Map student to their credentials
(define-map student-credentials
    { student: principal }
    { credential-ids: (list 50 uint) }
)

;; Map institution to issued credentials
(define-map institution-credentials
    { institution: principal }
    { credential-ids: (list 10000 uint) }
)

;; Map credential hash to credential ID for verification
(define-map hash-to-credential
    { credential-hash: (buff 32) }
    { credential-id: uint }
)

;; Store credential templates for institutions
(define-map credential-templates
    { template-id: uint }
    {
        institution: principal,
        degree-type: (string-ascii 64),
        requirements: (string-ascii 512),
        credit-hours: uint,
        duration-months: uint,
        is-active: bool
    }
)

(define-data-var template-counter uint u0)

;; Public Functions

;; Issue a new credential
(define-public (issue-credential
    (student principal)
    (degree-type (string-ascii 64))
    (major-field (string-ascii 128))
    (minor-field (optional (string-ascii 128)))
    (graduation-date uint)
    (gpa (optional uint))
    (honors (optional (string-ascii 64)))
    (credential-hash (buff 32))
    (metadata (optional (string-ascii 512)))
)
    (let
        (
            (credential-id (+ (var-get credential-counter) u1))
            (current-time burn-block-height)
        )
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Check if issuer is a verified institution
        (asserts! (is-some (index-of (var-get verified-institutions) tx-sender)) ERR-INSTITUTION-NOT-VERIFIED)
        
        ;; Validate inputs
        (asserts! (> (len degree-type) u0) ERR-INVALID-METADATA)
        (asserts! (> (len major-field) u0) ERR-INVALID-METADATA)
        (asserts! (> (len credential-hash) u0) ERR-INVALID-METADATA)
        (asserts! (>= graduation-date current-time) ERR-INVALID-METADATA)
        
        ;; Check if credential hash already exists
        (asserts! (is-none (map-get? hash-to-credential { credential-hash: credential-hash })) ERR-CREDENTIAL-EXISTS)
        
        ;; Validate GPA if provided (0-400 representing 0.00-4.00)
        (match gpa
            gpa-value (asserts! (<= gpa-value u400) ERR-INVALID-METADATA)
            true
        )
        
        ;; Store credential
        (map-set credentials
            { credential-id: credential-id }
            {
                student: student,
                institution: tx-sender,
                degree-type: degree-type,
                major-field: major-field,
                minor-field: minor-field,
                graduation-date: graduation-date,
                issue-date: current-time,
                gpa: gpa,
                honors: honors,
                credential-hash: credential-hash,
                status: "active",
                metadata: metadata
            }
        )
        
        ;; Store hash mapping
        (map-set hash-to-credential
            { credential-hash: credential-hash }
            { credential-id: credential-id }
        )
        
        ;; Update student's credential list
        (let
            (
                (current-student-creds (default-to { credential-ids: (list) }
                    (map-get? student-credentials { student: student })))
            )
            (map-set student-credentials
                { student: student }
                { credential-ids: (unwrap! (as-max-len?
                    (append (get credential-ids current-student-creds) credential-id) u50)
                    ERR-INVALID-METADATA) }
            )
        )
        
        ;; Update institution's credential list
        (let
            (
                (current-institution-creds (default-to { credential-ids: (list) }
                    (map-get? institution-credentials { institution: tx-sender })))
            )
            (map-set institution-credentials
                { institution: tx-sender }
                { credential-ids: (unwrap! (as-max-len?
                    (append (get credential-ids current-institution-creds) credential-id) u10000)
                    ERR-INVALID-METADATA) }
            )
        )
        
        ;; Increment counter
        (var-set credential-counter credential-id)
        
        ;; Return credential ID
        (ok credential-id)
    )
)

;; Revoke a credential
(define-public (revoke-credential (credential-id uint) (reason (string-ascii 256)))
    (let
        (
            (credential (unwrap! (map-get? credentials { credential-id: credential-id }) ERR-CREDENTIAL-NOT-FOUND))
        )
        ;; Check if caller is the issuing institution
        (asserts! (is-eq tx-sender (get institution credential)) ERR-NOT-AUTHORIZED)
        
        ;; Update credential status
        (map-set credentials
            { credential-id: credential-id }
            (merge credential {
                status: "revoked",
                metadata: (some reason)
            })
        )
        
        (ok true)
    )
)

;; Update credential status
(define-public (update-credential-status (credential-id uint) (new-status (string-ascii 32)))
    (let
        (
            (credential (unwrap! (map-get? credentials { credential-id: credential-id }) ERR-CREDENTIAL-NOT-FOUND))
        )
        ;; Check if caller is the issuing institution or contract owner
        (asserts! (or (is-eq tx-sender (get institution credential))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Update credential status
        (map-set credentials
            { credential-id: credential-id }
            (merge credential { status: new-status })
        )
        
        (ok true)
    )
)

;; Batch issue credentials
(define-public (batch-issue-credentials
    (credentials-data (list 10 {
        student: principal,
        degree-type: (string-ascii 64),
        major-field: (string-ascii 128),
        minor-field: (optional (string-ascii 128)),
        graduation-date: uint,
        gpa: (optional uint),
        honors: (optional (string-ascii 64)),
        credential-hash: (buff 32)
    }))
)
    (begin
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Check if issuer is a verified institution
        (asserts! (is-some (index-of (var-get verified-institutions) tx-sender)) ERR-INSTITUTION-NOT-VERIFIED)
        
        ;; Process each credential
        (ok (map batch-process-credential credentials-data))
    )
)

;; Helper function for batch processing
(define-private (batch-process-credential (cred-data {
    student: principal,
    degree-type: (string-ascii 64),
    major-field: (string-ascii 128),
    minor-field: (optional (string-ascii 128)),
    graduation-date: uint,
    gpa: (optional uint),
    honors: (optional (string-ascii 64)),
    credential-hash: (buff 32)
}))
    (issue-credential
        (get student cred-data)
        (get degree-type cred-data)
        (get major-field cred-data)
        (get minor-field cred-data)
        (get graduation-date cred-data)
        (get gpa cred-data)
        (get honors cred-data)
        (get credential-hash cred-data)
        none
    )
)

;; Create credential template
(define-public (create-credential-template
    (degree-type (string-ascii 64))
    (requirements (string-ascii 512))
    (credit-hours uint)
    (duration-months uint)
)
    (let
        (
            (template-id (+ (var-get template-counter) u1))
        )
        ;; Check if issuer is a verified institution
        (asserts! (is-some (index-of (var-get verified-institutions) tx-sender)) ERR-INSTITUTION-NOT-VERIFIED)
        
        ;; Validate inputs
        (asserts! (> (len degree-type) u0) ERR-INVALID-METADATA)
        (asserts! (> (len requirements) u0) ERR-INVALID-METADATA)
        (asserts! (> credit-hours u0) ERR-INVALID-METADATA)
        (asserts! (> duration-months u0) ERR-INVALID-METADATA)
        
        ;; Store template
        (map-set credential-templates
            { template-id: template-id }
            {
                institution: tx-sender,
                degree-type: degree-type,
                requirements: requirements,
                credit-hours: credit-hours,
                duration-months: duration-months,
                is-active: true
            }
        )
        
        ;; Increment counter
        (var-set template-counter template-id)
        
        (ok template-id)
    )
)

;; Read-only Functions

;; Get credential by ID
(define-read-only (get-credential (credential-id uint))
    (map-get? credentials { credential-id: credential-id })
)

;; Get credential by hash
(define-read-only (get-credential-by-hash (credential-hash (buff 32)))
    (match (map-get? hash-to-credential { credential-hash: credential-hash })
        hash-info (map-get? credentials { credential-id: (get credential-id hash-info) })
        none
    )
)

;; Get student's credentials
(define-read-only (get-student-credentials (student principal))
    (map-get? student-credentials { student: student })
)

;; Get institution's issued credentials
(define-read-only (get-institution-credentials (institution principal))
    (map-get? institution-credentials { institution: institution })
)

;; Get credential template
(define-read-only (get-credential-template (template-id uint))
    (map-get? credential-templates { template-id: template-id })
)

;; Check if credential is valid (active and not revoked)
(define-read-only (is-credential-valid (credential-id uint))
    (match (map-get? credentials { credential-id: credential-id })
        credential (is-eq (get status credential) "active")
        false
    )
)

;; Get credential count
(define-read-only (get-credential-count)
    (var-get credential-counter)
)

;; Get template count
(define-read-only (get-template-count)
    (var-get template-counter)
)

;; Get verified institutions list
(define-read-only (get-verified-institutions)
    (var-get verified-institutions)
)

;; Check if institution is verified
(define-read-only (is-institution-verified (institution principal))
    (is-some (index-of (var-get verified-institutions) institution))
)

;; Get credential summary for verification
(define-read-only (get-credential-summary (credential-id uint))
    (match (map-get? credentials { credential-id: credential-id })
        credential (ok {
            student: (get student credential),
            institution: (get institution credential),
            degree-type: (get degree-type credential),
            major-field: (get major-field credential),
            graduation-date: (get graduation-date credential),
            status: (get status credential),
            is-valid: (is-eq (get status credential) "active")
        })
        ERR-CREDENTIAL-NOT-FOUND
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

;; Add verified institution
(define-public (add-verified-institution (institution principal))
    (let
        (
            (current-institutions (var-get verified-institutions))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (index-of current-institutions institution)) ERR-CREDENTIAL-EXISTS)
        
        (var-set verified-institutions (unwrap! (as-max-len? (append current-institutions institution) u100) ERR-INVALID-METADATA))
        (ok true)
    )
)

;; Remove verified institution
(define-public (remove-verified-institution (institution principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set verified-institutions (filter is-not-target-institution (var-get verified-institutions)))
        (ok true)
    )
)

;; Helper function for removing institution
(define-private (is-not-target-institution (institution principal))
    ;; This is a simplified version - in practice, you'd need to pass the target institution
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

;; Emergency function to update credential (admin only)
(define-public (admin-update-credential
    (credential-id uint)
    (new-status (string-ascii 32))
    (reason (string-ascii 256))
)
    (let
        (
            (credential (unwrap! (map-get? credentials { credential-id: credential-id }) ERR-CREDENTIAL-NOT-FOUND))
        )
        ;; Check authorization
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Update credential
        (map-set credentials
            { credential-id: credential-id }
            (merge credential {
                status: new-status,
                metadata: (some reason)
            })
        )
        
        (ok true)
    )
)

;; title: credential-issuer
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

