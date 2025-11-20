;; Vulpine - Refugee Identity System
;; A portable digital identity system for displaced persons with reputation-based DeFi access
;; 
;; This contract enables refugees to build verifiable digital identities that:
;; - Persist across borders and jurisdictions
;; - Accumulate reputation through verified credentials
;; - Provide access to DeFi services based on identity scores
;; - Enable humanitarian organizations to verify and support beneficiaries
;; - Protect privacy through selective disclosure mechanisms

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_PARAMS (err u103))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u104))
(define-constant ERR_EXPIRED_CREDENTIAL (err u105))
(define-constant ERR_INVALID_VERIFIER (err u106))
(define-constant ERR_IDENTITY_FROZEN (err u107))
(define-constant ERR_INVALID_SCORE (err u108))

;; Identity status types
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_FROZEN u2)
(define-constant STATUS_VERIFIED u3)

;; Credential types
(define-constant CREDENTIAL_UNHCR u1)
(define-constant CREDENTIAL_GOVERNMENT u2)
(define-constant CREDENTIAL_NGO u3)
(define-constant CREDENTIAL_EDUCATION u4)
(define-constant CREDENTIAL_EMPLOYMENT u5)
(define-constant CREDENTIAL_FINANCIAL u6)

;; Reputation thresholds for DeFi access
(define-constant THRESHOLD_BASIC_FINANCE u100)
(define-constant THRESHOLD_MICROLOANS u300)
(define-constant THRESHOLD_REMITTANCE u200)
(define-constant THRESHOLD_SAVINGS u150)

;; Data Variables
(define-data-var identity-count uint u0)
(define-data-var verifier-count uint u0)
(define-data-var credential-count uint u0)
(define-data-var emergency-pause bool false)

;; Data Maps

;; Core identity structure
(define-map identities
    principal
    {
        identity-id: uint,
        created-at: uint,
        reputation-score: uint,
        status: uint,
        total-credentials: uint,
        last-updated: uint,
        privacy-level: uint,
        recovery-address: (optional principal)
    }
)

;; Identity credentials - verifiable claims from authorized entities
(define-map credentials
    {holder: principal, credential-id: uint}
    {
        credential-type: uint,
        issuer: principal,
        issued-at: uint,
        expires-at: uint,
        reputation-weight: uint,
        data-hash: (buff 32),
        verified: bool,
        revoked: bool
    }
)

;; Authorized verifiers (UNHCR, governments, NGOs, etc.)
(define-map verifiers
    principal
    {
        verifier-id: uint,
        organization-name: (string-ascii 100),
        verifier-type: uint,
        authorized-at: uint,
        active: bool,
        credentials-issued: uint,
        trust-score: uint
    }
)

;; DeFi service access tracking
(define-map service-access
    {holder: principal, service-type: uint}
    {
        access-granted: bool,
        first-access: uint,
        last-access: uint,
        access-count: uint,
        reputation-at-grant: uint
    }
)

;; Reputation history for auditing
(define-map reputation-history
    {holder: principal, timestamp: uint}
    {
        previous-score: uint,
        new-score: uint,
        reason: uint,
        modifier: principal
    }
)

;; Recovery delegations for lost access
(define-map recovery-delegations
    {holder: principal, delegate: principal}
    {
        authorized-at: uint,
        active: bool,
        recovery-count: uint
    }
)

;; Cross-reference credential holders to credential IDs
(define-map holder-credentials
    {holder: principal, index: uint}
    uint
)

;; Public Functions

;; Initialize a new refugee identity
(define-public (create-identity (recovery-address (optional principal)))
    (let
        (
            (caller tx-sender)
            (new-id (+ (var-get identity-count) u1))
        )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? identities caller)) ERR_ALREADY_EXISTS)
        
        (map-set identities caller {
            identity-id: new-id,
            created-at: stacks-block-height,
            reputation-score: u0,
            status: STATUS_ACTIVE,
            total-credentials: u0,
            last-updated: stacks-block-height,
            privacy-level: u2,
            recovery-address: recovery-address
        })
        
        (var-set identity-count new-id)
        (ok new-id)
    )
)

;; Register as an authorized verifier
(define-public (register-verifier (org-name (string-ascii 100)) (verifier-type uint))
    (let
        (
            (caller tx-sender)
            (new-verifier-id (+ (var-get verifier-count) u1))
        )
        (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? verifiers caller)) ERR_ALREADY_EXISTS)
        (asserts! (and (>= verifier-type u1) (<= verifier-type u6)) ERR_INVALID_PARAMS)
        
        (map-set verifiers caller {
            verifier-id: new-verifier-id,
            organization-name: org-name,
            verifier-type: verifier-type,
            authorized-at: stacks-block-height,
            active: true,
            credentials-issued: u0,
            trust-score: u100
        })
        
        (var-set verifier-count new-verifier-id)
        (ok new-verifier-id)
    )
)

;; Issue a credential to an identity holder
(define-public (issue-credential 
    (holder principal) 
    (credential-type uint) 
    (reputation-weight uint)
    (data-hash (buff 32))
    (validity-period uint))
    (let
        (
            (caller tx-sender)
            (verifier-data (unwrap! (map-get? verifiers caller) ERR_INVALID_VERIFIER))
            (identity-data (unwrap! (map-get? identities holder) ERR_NOT_FOUND))
            (new-credential-id (+ (var-get credential-count) u1))
            (current-credentials (get total-credentials identity-data))
            (old-reputation (get reputation-score identity-data))
        )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (get active verifier-data) ERR_INVALID_VERIFIER)
        (asserts! (and (>= credential-type u1) (<= credential-type u6)) ERR_INVALID_PARAMS)
        (asserts! (is-eq (get status identity-data) STATUS_ACTIVE) ERR_IDENTITY_FROZEN)
        
        ;; Store credential
        (map-set credentials
            {holder: holder, credential-id: new-credential-id}
            {
                credential-type: credential-type,
                issuer: caller,
                issued-at: stacks-block-height,
                expires-at: (+ stacks-block-height validity-period),
                reputation-weight: reputation-weight,
                data-hash: data-hash,
                verified: true,
                revoked: false
            }
        )
        
        ;; Update holder's credential index
        (map-set holder-credentials
            {holder: holder, index: current-credentials}
            new-credential-id
        )
        
        ;; Update verifier stats
        (map-set verifiers caller
            (merge verifier-data {
                credentials-issued: (+ (get credentials-issued verifier-data) u1)
            })
        )
        
        ;; Calculate new reputation (add this credential's weight)
        (let ((new-reputation (+ old-reputation reputation-weight)))
            ;; Record history
            (map-set reputation-history
                {holder: holder, timestamp: stacks-block-height}
                {
                    previous-score: old-reputation,
                    new-score: new-reputation,
                    reason: u1,
                    modifier: caller
                }
            )
            
            ;; Update identity with new reputation
            (map-set identities holder
                (merge identity-data {
                    total-credentials: (+ current-credentials u1),
                    reputation-score: new-reputation,
                    last-updated: stacks-block-height
                })
            )
        )
        
        (var-set credential-count new-credential-id)
        (ok new-credential-id)
    )
)

;; Request access to a DeFi service based on reputation
(define-public (request-service-access (service-type uint))
    (let
        (
            (caller tx-sender)
            (identity-data (unwrap! (map-get? identities caller) ERR_NOT_FOUND))
            (current-reputation (get reputation-score identity-data))
            (required-threshold (get-service-threshold service-type))
            (existing-access (map-get? service-access {holder: caller, service-type: service-type}))
        )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status identity-data) STATUS_ACTIVE) ERR_IDENTITY_FROZEN)
        (asserts! (>= current-reputation required-threshold) ERR_INSUFFICIENT_REPUTATION)
        
        (if (is-some existing-access)
            (let ((access-data (unwrap-panic existing-access)))
                (map-set service-access
                    {holder: caller, service-type: service-type}
                    (merge access-data {
                        last-access: stacks-block-height,
                        access-count: (+ (get access-count access-data) u1)
                    })
                )
            )
            (map-set service-access
                {holder: caller, service-type: service-type}
                {
                    access-granted: true,
                    first-access: stacks-block-height,
                    last-access: stacks-block-height,
                    access-count: u1,
                    reputation-at-grant: current-reputation
                }
            )
        )
        
        (ok true)
    )
)

;; Revoke a credential (by issuer only)
(define-public (revoke-credential (holder principal) (credential-id uint))
    (let
        (
            (caller tx-sender)
            (credential-data (unwrap! (map-get? credentials {holder: holder, credential-id: credential-id}) ERR_NOT_FOUND))
            (identity-data (unwrap! (map-get? identities holder) ERR_NOT_FOUND))
            (old-reputation (get reputation-score identity-data))
            (credential-weight (get reputation-weight credential-data))
        )
        (asserts! (is-eq caller (get issuer credential-data)) ERR_UNAUTHORIZED)
        (asserts! (not (get revoked credential-data)) ERR_INVALID_PARAMS)
        
        ;; Mark credential as revoked
        (map-set credentials
            {holder: holder, credential-id: credential-id}
            (merge credential-data {revoked: true})
        )
        
        ;; Reduce reputation by credential weight (if not already expired)
        (let ((new-reputation 
                (if (> (get expires-at credential-data) stacks-block-height)
                    (if (>= old-reputation credential-weight)
                        (- old-reputation credential-weight)
                        u0)
                    old-reputation)))
            
            ;; Record history
            (map-set reputation-history
                {holder: holder, timestamp: stacks-block-height}
                {
                    previous-score: old-reputation,
                    new-score: new-reputation,
                    reason: u2,
                    modifier: caller
                }
            )
            
            ;; Update identity reputation
            (map-set identities holder
                (merge identity-data {
                    reputation-score: new-reputation,
                    last-updated: stacks-block-height
                })
            )
        )
        
        (ok true)
    )
)

;; Set up recovery delegation
(define-public (authorize-recovery-delegate (delegate principal))
    (let
        (
            (caller tx-sender)
            (identity-data (unwrap! (map-get? identities caller) ERR_NOT_FOUND))
        )
        (asserts! (not (is-eq caller delegate)) ERR_INVALID_PARAMS)
        
        (map-set recovery-delegations
            {holder: caller, delegate: delegate}
            {
                authorized-at: stacks-block-height,
                active: true,
                recovery-count: u0
            }
        )
        
        (ok true)
    )
)

;; Recover identity through delegate
(define-public (recover-identity (original-holder principal) (new-address principal))
    (let
        (
            (caller tx-sender)
            (delegation-data (unwrap! (map-get? recovery-delegations {holder: original-holder, delegate: caller}) ERR_UNAUTHORIZED))
            (identity-data (unwrap! (map-get? identities original-holder) ERR_NOT_FOUND))
        )
        (asserts! (get active delegation-data) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? identities new-address)) ERR_ALREADY_EXISTS)
        
        ;; Transfer identity to new address
        (map-set identities new-address identity-data)
        (map-delete identities original-holder)
        
        ;; Update delegation
        (map-set recovery-delegations
            {holder: original-holder, delegate: caller}
            (merge delegation-data {
                recovery-count: (+ (get recovery-count delegation-data) u1)
            })
        )
        
        (ok true)
    )
)

;; Update privacy level
(define-public (set-privacy-level (level uint))
    (let
        (
            (caller tx-sender)
            (identity-data (unwrap! (map-get? identities caller) ERR_NOT_FOUND))
        )
        (asserts! (and (>= level u1) (<= level u3)) ERR_INVALID_PARAMS)
        
        (map-set identities caller
            (merge identity-data {privacy-level: level})
        )
        
        (ok true)
    )
)

;; Freeze identity (emergency use)
(define-public (freeze-identity (holder principal))
    (let
        (
            (identity-data (unwrap! (map-get? identities holder) ERR_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set identities holder
            (merge identity-data {status: STATUS_FROZEN})
        )
        
        (ok true)
    )
)

;; Unfreeze identity
(define-public (unfreeze-identity (holder principal))
    (let
        (
            (identity-data (unwrap! (map-get? identities holder) ERR_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set identities holder
            (merge identity-data {status: STATUS_ACTIVE})
        )
        
        (ok true)
    )
)

;; Toggle emergency pause
(define-public (toggle-emergency-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set emergency-pause (not (var-get emergency-pause)))
        (ok (var-get emergency-pause))
    )
)

;; Recalculate reputation score from all valid credentials
;; Useful after credentials expire or to verify current standing
(define-public (recalculate-reputation)
    (let
        (
            (caller tx-sender)
            (identity-data (unwrap! (map-get? identities caller) ERR_NOT_FOUND))
            (total-creds (get total-credentials identity-data))
            (old-reputation (get reputation-score identity-data))
        )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        
        ;; Calculate new reputation by iterating through credentials
        (let ((new-reputation (fold check-and-sum-credential 
                                    (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19)
                                    {holder: caller, total: total-creds, score: u0})))
            
            ;; Record history
            (map-set reputation-history
                {holder: caller, timestamp: stacks-block-height}
                {
                    previous-score: old-reputation,
                    new-score: (get score new-reputation),
                    reason: u3,
                    modifier: caller
                }
            )
            
            ;; Update identity
            (map-set identities caller
                (merge identity-data {
                    reputation-score: (get score new-reputation),
                    last-updated: stacks-block-height
                })
            )
            
            (ok (get score new-reputation))
        )
    )
)

;; Helper function for fold operation
(define-private (check-and-sum-credential (index uint) (state {holder: principal, total: uint, score: uint}))
    (if (>= index (get total state))
        state
        (match (map-get? holder-credentials {holder: (get holder state), index: index})
            credential-id
                (match (map-get? credentials {holder: (get holder state), credential-id: credential-id})
                    credential-data
                        (if (and 
                                (not (get revoked credential-data))
                                (> (get expires-at credential-data) stacks-block-height))
                            {
                                holder: (get holder state),
                                total: (get total state),
                                score: (+ (get score state) (get reputation-weight credential-data))
                            }
                            state)
                    state)
            state)
    )
)

;; Read-only Functions

;; Get identity details
(define-read-only (get-identity (holder principal))
    (map-get? identities holder)
)

;; Get credential details
(define-read-only (get-credential (holder principal) (credential-id uint))
    (map-get? credentials {holder: holder, credential-id: credential-id})
)

;; Get verifier details
(define-read-only (get-verifier (verifier principal))
    (map-get? verifiers verifier)
)

;; Check service access eligibility
(define-read-only (check-service-eligibility (holder principal) (service-type uint))
    (match (map-get? identities holder)
        identity-data
            (let ((required-threshold (get-service-threshold service-type)))
                (ok (>= (get reputation-score identity-data) required-threshold))
            )
        ERR_NOT_FOUND
    )
)

;; Get service access history
(define-read-only (get-service-access (holder principal) (service-type uint))
    (map-get? service-access {holder: holder, service-type: service-type})
)

;; Get credential by holder index
(define-read-only (get-credential-by-index (holder principal) (index uint))
    (match (map-get? holder-credentials {holder: holder, index: index})
        credential-id
            (map-get? credentials {holder: holder, credential-id: credential-id})
        none
    )
)

;; Check if credential is valid (not expired or revoked)
(define-read-only (is-credential-valid (holder principal) (credential-id uint))
    (match (map-get? credentials {holder: holder, credential-id: credential-id})
        credential-data
            (ok (and 
                (not (get revoked credential-data))
                (> (get expires-at credential-data) stacks-block-height)
            ))
        ERR_NOT_FOUND
    )
)

;; Get total system stats
(define-read-only (get-system-stats)
    (ok {
        total-identities: (var-get identity-count),
        total-verifiers: (var-get verifier-count),
        total-credentials: (var-get credential-count),
        emergency-pause: (var-get emergency-pause)
    })
)

;; Private Functions

;; Get service threshold based on type
(define-private (get-service-threshold (service-type uint))
    (if (is-eq service-type u1)
        THRESHOLD_BASIC_FINANCE
        (if (is-eq service-type u2)
            THRESHOLD_MICROLOANS
            (if (is-eq service-type u3)
                THRESHOLD_REMITTANCE
                (if (is-eq service-type u4)
                    THRESHOLD_SAVINGS
                    u500
                )
            )
        )
    )
)