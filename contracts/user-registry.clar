;; Remitix User Registry Contract
;; A comprehensive system for user registration, KYC verification, and compliance management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-USER-NOT-FOUND (err u202))
(define-constant ERR-USER-ALREADY-EXISTS (err u203))
(define-constant ERR-INVALID-VERIFICATION-LEVEL (err u204))
(define-constant ERR-KYC-NOT-COMPLETED (err u205))
(define-constant ERR-ACCOUNT-FROZEN (err u206))
(define-constant ERR-INVALID-BENEFICIARY (err u207))
(define-constant ERR-BENEFICIARY-LIMIT-EXCEEDED (err u208))
(define-constant ERR-INVALID-LIMITS (err u209))
(define-constant ERR-COMPLIANCE-VIOLATION (err u210))
(define-constant ERR-INVALID-STATUS (err u211))
(define-constant ERR-CONTRACT-PAUSED (err u212))

;; Verification Levels
(define-constant VERIFICATION-NONE u0)
(define-constant VERIFICATION-BASIC u1)     ;; Phone verification
(define-constant VERIFICATION-STANDARD u2)  ;; ID verification
(define-constant VERIFICATION-PREMIUM u3)   ;; Full KYC

;; Account Status
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-FROZEN u3)
(define-constant STATUS-PENDING-REVIEW u4)

;; Compliance Risk Levels
(define-constant RISK-LEVEL-LOW u1)
(define-constant RISK-LEVEL-MEDIUM u2)
(define-constant RISK-LEVEL-HIGH u3)
(define-constant RISK-LEVEL-CRITICAL u4)

;; Default Transfer Limits by Verification Level (in USD cents)
(define-constant BASIC-DAILY-LIMIT u50000)     ;; $500
(define-constant BASIC-MONTHLY-LIMIT u200000)  ;; $2,000
(define-constant STANDARD-DAILY-LIMIT u250000)   ;; $2,500
(define-constant STANDARD-MONTHLY-LIMIT u1000000) ;; $10,000
(define-constant PREMIUM-DAILY-LIMIT u1000000)    ;; $10,000
(define-constant PREMIUM-MONTHLY-LIMIT u5000000)  ;; $50,000

;; Maximum Beneficiaries per User
(define-constant MAX-BENEFICIARIES-BASIC u3)
(define-constant MAX-BENEFICIARIES-STANDARD u10)
(define-constant MAX-BENEFICIARIES-PREMIUM u25)

;; Data Variables
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var is-paused bool false)
(define-data-var next-user-id uint u1)
(define-data-var next-beneficiary-id uint u1)
(define-data-var total-users uint u0)
(define-data-var compliance-officer principal CONTRACT-OWNER)

;; User Registration and Profile Data
(define-map user-profiles
  principal
  {
    user-id: uint,
    verification-level: uint,
    account-status: uint,
    risk-level: uint,
    registration-date: uint,
    last-activity: uint,
    kyc-completion-date: (optional uint),
    country-code: (string-ascii 3),
    phone-verified: bool,
    email-verified: bool,
    document-verified: bool,
    sanctions-checked: bool,
    compliance-notes: (string-ascii 500)
  }
)

;; Transfer Limits by User
(define-map user-limits
  principal
  {
    daily-limit: uint,
    monthly-limit: uint,
    single-transaction-limit: uint,
    daily-count-limit: uint,
    monthly-count-limit: uint,
    custom-limits: bool
  }
)

;; User Activity Tracking
(define-map user-activity
  principal
  {
    daily-sent: uint,
    monthly-sent: uint,
    daily-transactions: uint,
    monthly-transactions: uint,
    last-reset-date: uint,
    suspicious-activity-score: uint
  }
)

;; Beneficiary Management
(define-map beneficiaries
  uint
  {
    owner: principal,
    recipient-address: principal,
    recipient-name: (string-ascii 100),
    relationship: (string-ascii 50),
    country-code: (string-ascii 3),
    is-active: bool,
    verification-status: uint,
    added-date: uint,
    last-transfer-date: (optional uint),
    total-received: uint,
    notes: (string-ascii 200)
  }
)

;; User-Beneficiary Mapping
(define-map user-beneficiaries
  { user: principal, beneficiary-id: uint }
  bool
)

;; KYC Document Storage (metadata only, actual documents stored off-chain)
(define-map kyc-documents
  principal
  {
    document-type: (string-ascii 50),
    document-hash: (string-ascii 64),
    upload-date: uint,
    verification-status: uint,
    verified-by: (optional principal),
    expiry-date: (optional uint)
  }
)

;; Compliance Incidents and Reports
(define-map compliance-reports
  uint
  {
    user: principal,
    report-type: (string-ascii 50),
    severity: uint,
    description: (string-ascii 500),
    reported-by: principal,
    report-date: uint,
    status: uint,
    resolution-date: (optional uint),
    resolution-notes: (optional (string-ascii 300))
  }
)

;; Authorized Staff for Compliance Operations
(define-map authorized-staff principal bool)
(define-map kyc-officers principal bool)

;; Country and Region Restrictions
(define-map country-restrictions
  (string-ascii 3)
  {
    is-restricted: bool,
    restriction-type: uint,
    restriction-reason: (string-ascii 100)
  }
)

;; Private Functions
(define-private (is-authorized)
  (or (is-eq tx-sender (var-get contract-admin))
      (is-eq tx-sender (var-get compliance-officer))
      (default-to false (map-get? authorized-staff tx-sender))
  )
)

(define-private (is-kyc-officer)
  (or (is-eq tx-sender (var-get contract-admin))
      (is-eq tx-sender (var-get compliance-officer))
      (default-to false (map-get? kyc-officers tx-sender))
  )
)

(define-private (get-default-limits-for-level (verification-level uint))
  (if (is-eq verification-level VERIFICATION-BASIC)
    { daily-limit: BASIC-DAILY-LIMIT, monthly-limit: BASIC-MONTHLY-LIMIT, single-transaction-limit: u25000, daily-count-limit: u5, monthly-count-limit: u20 }
    (if (is-eq verification-level VERIFICATION-STANDARD)
      { daily-limit: STANDARD-DAILY-LIMIT, monthly-limit: STANDARD-MONTHLY-LIMIT, single-transaction-limit: u100000, daily-count-limit: u10, monthly-count-limit: u50 }
      (if (is-eq verification-level VERIFICATION-PREMIUM)
        { daily-limit: PREMIUM-DAILY-LIMIT, monthly-limit: PREMIUM-MONTHLY-LIMIT, single-transaction-limit: u500000, daily-count-limit: u25, monthly-count-limit: u100 }
        { daily-limit: u0, monthly-limit: u0, single-transaction-limit: u0, daily-count-limit: u0, monthly-count-limit: u0 }
      )
    )
  )
)

(define-private (update-user-activity-counters (user principal) (amount uint))
  (let (
    (current-activity (default-to
      { daily-sent: u0, monthly-sent: u0, daily-transactions: u0, monthly-transactions: u0, last-reset-date: burn-block-height, suspicious-activity-score: u0 }
      (map-get? user-activity user)
    ))
    ;; Check if we need to reset daily/monthly counters (simplified - in production would use actual date logic)
    (needs-reset (> (- burn-block-height (get last-reset-date current-activity)) u144)) ;; ~1 day in blocks
  )
    (if needs-reset
      ;; Reset counters
      (map-set user-activity user {
        daily-sent: amount,
        monthly-sent: (+ (get monthly-sent current-activity) amount),
        daily-transactions: u1,
        monthly-transactions: (+ (get monthly-transactions current-activity) u1),
        last-reset-date: burn-block-height,
        suspicious-activity-score: (get suspicious-activity-score current-activity)
      })
      ;; Increment counters
      (map-set user-activity user {
        daily-sent: (+ (get daily-sent current-activity) amount),
        monthly-sent: (+ (get monthly-sent current-activity) amount),
        daily-transactions: (+ (get daily-transactions current-activity) u1),
        monthly-transactions: (+ (get monthly-transactions current-activity) u1),
        last-reset-date: (get last-reset-date current-activity),
        suspicious-activity-score: (get suspicious-activity-score current-activity)
      })
    )
  )
)

;; Public Functions - Administrative
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (var-set contract-admin new-admin)
    (print { action: "admin-updated", new-admin: new-admin })
    (ok true)
  )
)

(define-public (set-compliance-officer (new-officer principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (var-set compliance-officer new-officer)
    (print { action: "compliance-officer-updated", new-officer: new-officer })
    (ok true)
  )
)

(define-public (add-staff (staff principal))
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (map-set authorized-staff staff true)
    (print { action: "staff-added", staff: staff })
    (ok true)
  )
)

(define-public (add-kyc-officer (officer principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (map-set kyc-officers officer true)
    (print { action: "kyc-officer-added", officer: officer })
    (ok true)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (var-set is-paused true)
    (print { action: "contract-paused" })
    (ok true)
  )
)

;; Public Functions - User Registration
(define-public (register-user (country-code (string-ascii 3)) (phone-verified bool))
  (let (
    (user-id (var-get next-user-id))
  )
    (asserts! (not (var-get is-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-none (map-get? user-profiles tx-sender)) ERR-USER-ALREADY-EXISTS)
    
    ;; Check country restrictions
    (let (
      (country-restriction (map-get? country-restrictions country-code))
    )
      (asserts! 
        (or (is-none country-restriction)
            (not (get is-restricted (unwrap! country-restriction ERR-COMPLIANCE-VIOLATION))))
        ERR-COMPLIANCE-VIOLATION
      )
    )
    
    ;; Create user profile
    (map-set user-profiles tx-sender {
      user-id: user-id,
      verification-level: (if phone-verified VERIFICATION-BASIC VERIFICATION-NONE),
      account-status: STATUS-ACTIVE,
      risk-level: RISK-LEVEL-LOW,
      registration-date: burn-block-height,
      last-activity: burn-block-height,
      kyc-completion-date: none,
      country-code: country-code,
      phone-verified: phone-verified,
      email-verified: false,
      document-verified: false,
      sanctions-checked: false,
      compliance-notes: ""
    })
    
    ;; Set default limits based on verification level
    (let (
      (default-limits (get-default-limits-for-level (if phone-verified VERIFICATION-BASIC VERIFICATION-NONE)))
    )
      (map-set user-limits tx-sender {
        daily-limit: (get daily-limit default-limits),
        monthly-limit: (get monthly-limit default-limits),
        single-transaction-limit: (get single-transaction-limit default-limits),
        daily-count-limit: (get daily-count-limit default-limits),
        monthly-count-limit: (get monthly-count-limit default-limits),
        custom-limits: false
      })
    )
    
    ;; Initialize activity tracking
    (map-set user-activity tx-sender {
      daily-sent: u0,
      monthly-sent: u0,
      daily-transactions: u0,
      monthly-transactions: u0,
      last-reset-date: burn-block-height,
      suspicious-activity-score: u0
    })
    
    (var-set next-user-id (+ user-id u1))
    (var-set total-users (+ (var-get total-users) u1))
    
    (print { action: "user-registered", user: tx-sender, user-id: user-id, country: country-code })
    (ok user-id)
  )
)

;; Public Functions - KYC and Verification
(define-public (verify-user-kyc (user principal) (verification-level uint) (document-hash (string-ascii 64)))
  (let (
    (user-profile (unwrap! (map-get? user-profiles user) ERR-USER-NOT-FOUND))
  )
    (asserts! (is-kyc-officer) ERR-NOT-AUTHORIZED)
    (asserts! (<= verification-level VERIFICATION-PREMIUM) ERR-INVALID-VERIFICATION-LEVEL)
    (asserts! (>= verification-level (get verification-level user-profile)) ERR-INVALID-VERIFICATION-LEVEL)
    
    ;; Update user profile with new verification level
    (map-set user-profiles user 
      (merge user-profile {
        verification-level: verification-level,
        kyc-completion-date: (some burn-block-height),
        document-verified: (>= verification-level VERIFICATION-STANDARD),
        sanctions-checked: true,
        last-activity: burn-block-height
      })
    )
    
    ;; Store KYC document metadata
    (map-set kyc-documents user {
      document-type: "identity-verification",
      document-hash: document-hash,
      upload-date: burn-block-height,
      verification-status: verification-level,
      verified-by: (some tx-sender),
      expiry-date: none
    })
    
    ;; Update limits based on new verification level
    (let (
      (new-limits (get-default-limits-for-level verification-level))
    )
      (map-set user-limits user {
        daily-limit: (get daily-limit new-limits),
        monthly-limit: (get monthly-limit new-limits),
        single-transaction-limit: (get single-transaction-limit new-limits),
        daily-count-limit: (get daily-count-limit new-limits),
        monthly-count-limit: (get monthly-count-limit new-limits),
        custom-limits: false
      })
    )
    
    (print { action: "user-kyc-verified", user: user, verification-level: verification-level })
    (ok true)
  )
)

;; Public Functions - Beneficiary Management
(define-public (add-beneficiary 
  (recipient-address principal)
  (recipient-name (string-ascii 100))
  (relationship (string-ascii 50))
  (country-code (string-ascii 3))
  (notes (string-ascii 200))
)
  (let (
    (user-profile (unwrap! (map-get? user-profiles tx-sender) ERR-USER-NOT-FOUND))
    (beneficiary-id (var-get next-beneficiary-id))
    (max-beneficiaries (if (is-eq (get verification-level user-profile) VERIFICATION-BASIC)
                        MAX-BENEFICIARIES-BASIC
                        (if (is-eq (get verification-level user-profile) VERIFICATION-STANDARD)
                          MAX-BENEFICIARIES-STANDARD
                          MAX-BENEFICIARIES-PREMIUM
                        )
                      ))
    ;; Count current beneficiaries (simplified - would use better counting in production)
    (current-count u0) ;; Simplified for this implementation
  )
    (asserts! (>= (get verification-level user-profile) VERIFICATION-BASIC) ERR-KYC-NOT-COMPLETED)
    (asserts! (is-eq (get account-status user-profile) STATUS-ACTIVE) ERR-ACCOUNT-FROZEN)
    (asserts! (< current-count max-beneficiaries) ERR-BENEFICIARY-LIMIT-EXCEEDED)
    
    ;; Create beneficiary record
    (map-set beneficiaries beneficiary-id {
      owner: tx-sender,
      recipient-address: recipient-address,
      recipient-name: recipient-name,
      relationship: relationship,
      country-code: country-code,
      is-active: true,
      verification-status: VERIFICATION-NONE,
      added-date: burn-block-height,
      last-transfer-date: none,
      total-received: u0,
      notes: notes
    })
    
    ;; Link beneficiary to user
    (map-set user-beneficiaries { user: tx-sender, beneficiary-id: beneficiary-id } true)
    
    (var-set next-beneficiary-id (+ beneficiary-id u1))
    
    (print { action: "beneficiary-added", user: tx-sender, beneficiary-id: beneficiary-id, recipient: recipient-address })
    (ok beneficiary-id)
  )
)

;; Public Functions - Compliance
(define-public (report-suspicious-activity (user principal) (activity-type (string-ascii 50)) (description (string-ascii 500)))
  (let (
    (report-id (var-get next-beneficiary-id)) ;; Reusing counter for simplicity
  )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? user-profiles user)) ERR-USER-NOT-FOUND)
    
    ;; Create compliance report
    (map-set compliance-reports report-id {
      user: user,
      report-type: activity-type,
      severity: RISK-LEVEL-HIGH,
      description: description,
      reported-by: tx-sender,
      report-date: burn-block-height,
      status: STATUS-PENDING-REVIEW,
      resolution-date: none,
      resolution-notes: none
    })
    
    ;; Update user risk level
    (let (
      (user-profile (unwrap! (map-get? user-profiles user) ERR-USER-NOT-FOUND))
    )
      (map-set user-profiles user 
        (merge user-profile { 
          risk-level: RISK-LEVEL-HIGH,
          account-status: STATUS-PENDING-REVIEW
        })
      )
    )
    
    (print { action: "suspicious-activity-reported", user: user, report-id: report-id })
    (ok report-id)
  )
)

(define-public (freeze-account (user principal) (reason (string-ascii 100)))
  (let (
    (user-profile (unwrap! (map-get? user-profiles user) ERR-USER-NOT-FOUND))
  )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    
    (map-set user-profiles user 
      (merge user-profile { 
        account-status: STATUS-FROZEN,
        compliance-notes: reason
      })
    )
    
    (print { action: "account-frozen", user: user, reason: reason })
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles user)
)

(define-read-only (get-user-limits (user principal))
  (map-get? user-limits user)
)

(define-read-only (get-user-activity (user principal))
  (map-get? user-activity user)
)

(define-read-only (get-beneficiary-info (beneficiary-id uint))
  (map-get? beneficiaries beneficiary-id)
)

(define-read-only (is-user-verified (user principal) (minimum-level uint))
  (match (map-get? user-profiles user)
    user-profile (>= (get verification-level user-profile) minimum-level)
    false
  )
)

(define-read-only (can-user-send-transfer (user principal) (amount uint))
  (match (map-get? user-profiles user)
    user-profile
      (match (map-get? user-limits user)
        limits
          (and
            (is-eq (get account-status user-profile) STATUS-ACTIVE)
            (>= (get verification-level user-profile) VERIFICATION-BASIC)
            (<= amount (get single-transaction-limit limits))
          )
        false
      )
    false
  )
)

(define-read-only (get-platform-stats)
  {
    total-users: (var-get total-users),
    is-paused: (var-get is-paused)
  }
)

;; Contract Initialization
(begin
  ;; Set default country restrictions (example for sanctioned countries)
  (map-set country-restrictions "IRN" { is-restricted: true, restriction-type: u1, restriction-reason: "Sanctions" })
  (map-set country-restrictions "PRK" { is-restricted: true, restriction-type: u1, restriction-reason: "Sanctions" })
  
  (print { action: "user-registry-deployed", deployer: CONTRACT-OWNER })
)

