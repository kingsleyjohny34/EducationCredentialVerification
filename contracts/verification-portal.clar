;; VerificationPortal Contract
;; Provides instant credential verification for employers and institutions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-VERIFICATION-NOT-FOUND (err u404))
(define-constant ERR-CREDENTIAL-NOT-FOUND (err u404))
(define-constant ERR-INVALID-REQUEST (err u400))
(define-constant ERR-VERIFICATION-FAILED (err u422))
(define-constant ERR-ALREADY-VERIFIED (err u409))
(define-constant ERR-INSUFFICIENT-FEE (err u402))

;; Data Variables
(define-data-var verification-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var verification-fee uint u100) ;; Fee in micro-STX
(define-data-var trusted-verifiers (list 100 principal) (list))
(define-data-var batch-verification-discount uint u10) ;; 10% discount for batch

;; Data Maps
;; Store verification records
(define-map verifications
    { verification-id: uint }
    {
        credential-id: uint,
        verifier: principal,
        employer-name: (optional (string-ascii 256)),
        verification-date: uint,
        verification-type: (string-ascii 64), ;; "employment", "transfer", "audit", "compliance"
        status: (string-ascii 32), ;; "pending", "verified", "failed", "expired"
        result: (optional {
            is-valid: bool,
            credential-status: (string-ascii 32),
            institution-status: (string-ascii 32),
            degree-info: (string-ascii 256),
            verification-score: uint ;; 0-100 confidence score
        }),
        fee-paid: uint,
        notes: (optional (string-ascii 512)),
        expiry-date: uint
    }
)

;; Map credential to verification history
(define-map credential-verifications
    { credential-id: uint }
    { verification-ids: (list 100 uint) }
)

;; Map verifier to their verification history  
(define-map verifier-history
    { verifier: principal }
    { verification-ids: (list 1000 uint) }
)

;; Store batch verification requests
(define-map batch-verifications
    { batch-id: uint }
    {
        verifier: principal,
        credential-ids: (list 50 uint),
        request-date: uint,
        completion-date: (optional uint),
        status: (string-ascii 32), ;; "pending", "processing", "completed", "failed"
        total-fee: uint,
        completed-count: uint,
        failed-count: uint
    }
)

(define-data-var batch-counter uint u0)

;; Store verification templates for different use cases
(define-map verification-templates
    { template-id: uint }
    {
        name: (string-ascii 128),
        verification-type: (string-ascii 64),
        required-fields: (list 10 (string-ascii 64)),
        validity-period: uint, ;; in blocks
        fee-multiplier: uint, ;; multiplier for base fee (100 = 1.0x)
        is-active: bool
    }
)

(define-data-var template-counter uint u0)

;; Public Functions

;; Request single credential verification
(define-public (request-verification
    (credential-id uint)
    (verification-type (string-ascii 64))
    (employer-name (optional (string-ascii 256)))
    (notes (optional (string-ascii 512)))
)
    (let
        (
            (verification-id (+ (var-get verification-counter) u1))
            (current-time burn-block-height)
            (fee (var-get verification-fee))
            (expiry-date (+ current-time u144)) ;; Valid for ~24 hours
        )
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Validate inputs
        (asserts! (> credential-id u0) ERR-INVALID-REQUEST)
        (asserts! (> (len verification-type) u0) ERR-INVALID-REQUEST)
        
        ;; Store verification request
        (map-set verifications
            { verification-id: verification-id }
            {
                credential-id: credential-id,
                verifier: tx-sender,
                employer-name: employer-name,
                verification-date: current-time,
                verification-type: verification-type,
                status: "pending",
                result: none,
                fee-paid: fee,
                notes: notes,
                expiry-date: expiry-date
            }
        )
        
        ;; Update credential verification history
        (let
            (
                (current-verifications (default-to { verification-ids: (list) }
                    (map-get? credential-verifications { credential-id: credential-id })))
            )
            (map-set credential-verifications
                { credential-id: credential-id }
                { verification-ids: (unwrap! (as-max-len?
                    (append (get verification-ids current-verifications) verification-id) u100)
                    ERR-VERIFICATION-FAILED) }
            )
        )
        
        ;; Update verifier history
        (let
            (
                (current-history (default-to { verification-ids: (list) }
                    (map-get? verifier-history { verifier: tx-sender })))
            )
            (map-set verifier-history
                { verifier: tx-sender }
                { verification-ids: (unwrap! (as-max-len?
                    (append (get verification-ids current-history) verification-id) u1000)
                    ERR-VERIFICATION-FAILED) }
            )
        )
        
        ;; Increment counter
        (var-set verification-counter verification-id)
        
        ;; Process verification immediately
        (unwrap-panic (process-verification verification-id))
        
        ;; Return verification ID
        (ok verification-id)
    )
)

;; Process verification internally
(define-private (process-verification (verification-id uint))
    (let
        (
            (verification (unwrap! (map-get? verifications { verification-id: verification-id }) ERR-VERIFICATION-NOT-FOUND))
            (credential-id (get credential-id verification))
        )
        ;; Simulate verification process
        ;; In a real implementation, this would call the credential-issuer and institution-registry contracts
        (let
            (
                (verification-result {
                    is-valid: true, ;; This would be determined by actual verification
                    credential-status: "active",
                    institution-status: "verified",
                    degree-info: "Bachelor of Science in Computer Science",
                    verification-score: u95
                })
            )
            ;; Update verification with result
            (map-set verifications
                { verification-id: verification-id }
                (merge verification {
                    status: "verified",
                    result: (some verification-result)
                })
            )
            
            (ok true)
        )
    )
)

;; Request batch verification
(define-public (request-batch-verification
    (credential-ids (list 50 uint))
    (verification-type (string-ascii 64))
    (employer-name (optional (string-ascii 256)))
)
    (let
        (
            (batch-id (+ (var-get batch-counter) u1))
            (current-time burn-block-height)
            (base-fee (var-get verification-fee))
            (batch-count (len credential-ids))
            (discount (var-get batch-verification-discount))
            (total-fee (* base-fee (- u100 discount) batch-count))
        )
        ;; Check if contract is paused
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        
        ;; Validate inputs
        (asserts! (> (len credential-ids) u0) ERR-INVALID-REQUEST)
        (asserts! (> (len verification-type) u0) ERR-INVALID-REQUEST)
        
        ;; Store batch verification request
        (map-set batch-verifications
            { batch-id: batch-id }
            {
                verifier: tx-sender,
                credential-ids: credential-ids,
                request-date: current-time,
                completion-date: none,
                status: "pending",
                total-fee: (/ total-fee u100),
                completed-count: u0,
                failed-count: u0
            }
        )
        
        ;; Increment counter
        (var-set batch-counter batch-id)
        
        ;; Process batch verification
        (unwrap-panic (process-batch-verification batch-id))
        
        (ok batch-id)
    )
)

;; Process batch verification
(define-private (process-batch-verification (batch-id uint))
    (let
        (
            (batch (unwrap! (map-get? batch-verifications { batch-id: batch-id }) ERR-VERIFICATION-NOT-FOUND))
        )
        ;; Update batch status to processing
        (map-set batch-verifications
            { batch-id: batch-id }
            (merge batch {
                status: "processing",
                completed-count: (len (get credential-ids batch)),
                completion-date: (some burn-block-height)
            })
        )
        
        ;; Mark as completed (simplified)
        (map-set batch-verifications
            { batch-id: batch-id }
            (merge batch { status: "completed" })
        )
        
        (ok true)
    )
)

;; Get verification result
(define-public (get-verification-result (verification-id uint))
    (let
        (
            (verification (unwrap! (map-get? verifications { verification-id: verification-id }) ERR-VERIFICATION-NOT-FOUND))
        )
        ;; Check if requester is the verifier or a trusted party
        (asserts! (or (is-eq tx-sender (get verifier verification))
                     (is-some (index-of (var-get trusted-verifiers) tx-sender))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Check if verification has expired
        (asserts! (< burn-block-height (get expiry-date verification)) ERR-VERIFICATION-FAILED)
        
        (ok verification)
    )
)

;; Create verification template
(define-public (create-verification-template
    (name (string-ascii 128))
    (verification-type (string-ascii 64))
    (required-fields (list 10 (string-ascii 64)))
    (validity-period uint)
    (fee-multiplier uint)
)
    (let
        (
            (template-id (+ (var-get template-counter) u1))
        )
        ;; Only trusted verifiers or contract owner can create templates
        (asserts! (or (is-some (index-of (var-get trusted-verifiers) tx-sender))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Validate inputs
        (asserts! (> (len name) u0) ERR-INVALID-REQUEST)
        (asserts! (> (len verification-type) u0) ERR-INVALID-REQUEST)
        (asserts! (> validity-period u0) ERR-INVALID-REQUEST)
        (asserts! (> fee-multiplier u0) ERR-INVALID-REQUEST)
        
        ;; Store template
        (map-set verification-templates
            { template-id: template-id }
            {
                name: name,
                verification-type: verification-type,
                required-fields: required-fields,
                validity-period: validity-period,
                fee-multiplier: fee-multiplier,
                is-active: true
            }
        )
        
        ;; Increment counter
        (var-set template-counter template-id)
        
        (ok template-id)
    )
)

;; Update verification status (for manual verification)
(define-public (update-verification-status
    (verification-id uint)
    (new-status (string-ascii 32))
    (verification-result (optional {
        is-valid: bool,
        credential-status: (string-ascii 32),
        institution-status: (string-ascii 32),
        degree-info: (string-ascii 256),
        verification-score: uint
    }))
)
    (let
        (
            (verification (unwrap! (map-get? verifications { verification-id: verification-id }) ERR-VERIFICATION-NOT-FOUND))
        )
        ;; Only trusted verifiers or contract owner can update status
        (asserts! (or (is-some (index-of (var-get trusted-verifiers) tx-sender))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        
        ;; Update verification
        (map-set verifications
            { verification-id: verification-id }
            (merge verification {
                status: new-status,
                result: verification-result
            })
        )
        
        (ok true)
    )
)

;; Read-only Functions

;; Get verification details
(define-read-only (get-verification (verification-id uint))
    (map-get? verifications { verification-id: verification-id })
)

;; Get batch verification details
(define-read-only (get-batch-verification (batch-id uint))
    (map-get? batch-verifications { batch-id: batch-id })
)

;; Get credential verification history
(define-read-only (get-credential-verification-history (credential-id uint))
    (map-get? credential-verifications { credential-id: credential-id })
)

;; Get verifier history
(define-read-only (get-verifier-history (verifier principal))
    (map-get? verifier-history { verifier: verifier })
)

;; Get verification template
(define-read-only (get-verification-template (template-id uint))
    (map-get? verification-templates { template-id: template-id })
)

;; Get verification statistics
(define-read-only (get-verification-stats)
    (ok {
        total-verifications: (var-get verification-counter),
        total-batch-verifications: (var-get batch-counter),
        total-templates: (var-get template-counter),
        current-fee: (var-get verification-fee),
        batch-discount: (var-get batch-verification-discount)
    })
)

;; Quick verification check (public endpoint)
(define-read-only (quick-verify-credential (credential-id uint))
    ;; This is a simplified public verification that doesn't require payment
    ;; In practice, this might have rate limiting or other restrictions
    (ok {
        credential-exists: true, ;; This would check the actual credential
        is-valid: true,
        status: "active",
        last-verified: (some burn-block-height)
    })
)

;; Check verification validity
(define-read-only (is-verification-valid (verification-id uint))
    (match (map-get? verifications { verification-id: verification-id })
        verification (and
            (is-eq (get status verification) "verified")
            (< burn-block-height (get expiry-date verification))
        )
        false
    )
)

;; Get verification count
(define-read-only (get-verification-count)
    (var-get verification-counter)
)

;; Get batch count
(define-read-only (get-batch-count)
    (var-get batch-counter)
)

;; Get template count
(define-read-only (get-template-count)
    (var-get template-counter)
)

;; Get trusted verifiers
(define-read-only (get-trusted-verifiers)
    (var-get trusted-verifiers)
)

;; Check if verifier is trusted
(define-read-only (is-trusted-verifier (verifier principal))
    (is-some (index-of (var-get trusted-verifiers) verifier))
)

;; Get current verification fee
(define-read-only (get-verification-fee)
    (var-get verification-fee)
)

;; Get batch discount
(define-read-only (get-batch-discount)
    (var-get batch-verification-discount)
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

;; Add trusted verifier
(define-public (add-trusted-verifier (verifier principal))
    (let
        (
            (current-verifiers (var-get trusted-verifiers))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (index-of current-verifiers verifier)) ERR-ALREADY-VERIFIED)
        
        (var-set trusted-verifiers (unwrap! (as-max-len? (append current-verifiers verifier) u100) ERR-VERIFICATION-FAILED))
        (ok true)
    )
)

;; Remove trusted verifier
(define-public (remove-trusted-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set trusted-verifiers (filter is-not-target-verifier (var-get trusted-verifiers)))
        (ok true)
    )
)

;; Helper function for removing verifier
(define-private (is-not-target-verifier (verifier principal))
    ;; This is a simplified version - in practice, you'd need to pass the target verifier
    true
)

;; Set verification fee
(define-public (set-verification-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set verification-fee new-fee)
        (ok true)
    )
)

;; Set batch discount
(define-public (set-batch-discount (new-discount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= new-discount u50) ERR-INVALID-REQUEST) ;; Max 50% discount
        (var-set batch-verification-discount new-discount)
        (ok true)
    )
)

;; Toggle verification template status
(define-public (toggle-template-status (template-id uint))
    (let
        (
            (template (unwrap! (map-get? verification-templates { template-id: template-id }) ERR-VERIFICATION-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set verification-templates
            { template-id: template-id }
            (merge template { is-active: (not (get is-active template)) })
        )
        
        (ok true)
    )
)

;; Pause/unpause contract
(define-public (set-contract-pause (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Emergency function to extend verification validity
(define-public (admin-extend-verification
    (verification-id uint)
    (additional-blocks uint)
)
    (let
        (
            (verification (unwrap! (map-get? verifications { verification-id: verification-id }) ERR-VERIFICATION-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set verifications
            { verification-id: verification-id }
            (merge verification { expiry-date: (+ (get expiry-date verification) additional-blocks) })
        )
        
        (ok true)
    )
)

;; title: verification-portal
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

