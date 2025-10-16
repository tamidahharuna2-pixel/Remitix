;; Remitix Remittance Core Contract
;; A comprehensive system for managing cross-border transfers and exchange rates

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-TRANSFER-NOT-FOUND (err u104))
(define-constant ERR-TRANSFER-ALREADY-COMPLETED (err u105))
(define-constant ERR-TRANSFER-CANCELLED (err u106))
(define-constant ERR-INVALID-CURRENCY (err u107))
(define-constant ERR-EXCHANGE-RATE-NOT-SET (err u108))
(define-constant ERR-TRANSFER-EXPIRED (err u109))
(define-constant ERR-INVALID-RECIPIENT (err u110))
(define-constant ERR-MINIMUM-TRANSFER-AMOUNT (err u111))
(define-constant ERR-MAXIMUM-TRANSFER-AMOUNT (err u112))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u113))
(define-constant ERR-CONTRACT-PAUSED (err u114))

;; Transfer Status Constants
(define-constant STATUS-PENDING u1)
(define-constant STATUS-PROCESSING u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-CANCELLED u4)
(define-constant STATUS-EXPIRED u5)

;; Transfer Types
(define-constant TRANSFER-TYPE-ECONOMY u1)
(define-constant TRANSFER-TYPE-STANDARD u2)
(define-constant TRANSFER-TYPE-EXPRESS u3)

;; Currency Codes (using uint for efficiency)
(define-constant CURRENCY-USD u100)
(define-constant CURRENCY-EUR u101)
(define-constant CURRENCY-GBP u102)
(define-constant CURRENCY-JPY u103)
(define-constant CURRENCY-STX u200)
(define-constant CURRENCY-BTC u201)
(define-constant CURRENCY-USDC u202)

;; Fee Rates (basis points - 100 = 1%)
(define-constant BASE-FEE-RATE u150)  ;; 1.5%
(define-constant EXPRESS-FEE-ADDON u500)  ;; 5 USD equivalent
(define-constant STANDARD-FEE-ADDON u200)  ;; 2 USD equivalent

;; Transfer Limits
(define-constant MIN-TRANSFER-AMOUNT u100)  ;; $1 equivalent
(define-constant MAX-TRANSFER-AMOUNT u5000000)  ;; $50,000 equivalent
(define-constant TRANSFER-EXPIRY-BLOCKS u1008)  ;; ~1 week in blocks

;; Data Variables
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var is-paused bool false)
(define-data-var next-transfer-id uint u1)
(define-data-var total-transfers-count uint u0)
(define-data-var total-volume-processed uint u0)
(define-data-var platform-fee-balance uint u0)

;; Exchange Rate Storage (source-currency * 1000000 + target-currency -> rate in micro units)
(define-map exchange-rates 
  { source-currency: uint, target-currency: uint } 
  { rate: uint, last-updated: uint }
)

;; Currency Information
(define-map currency-info
  uint
  {
    symbol: (string-ascii 10),
    decimals: uint,
    is-active: bool,
    min-transfer: uint,
    max-transfer: uint
  }
)

;; Transfer Records
(define-map transfers
  uint
  {
    sender: principal,
    recipient: principal,
    source-currency: uint,
    target-currency: uint,
    source-amount: uint,
    target-amount: uint,
    exchange-rate: uint,
    transfer-type: uint,
    status: uint,
    fee-amount: uint,
    created-at: uint,
    completed-at: (optional uint),
    expires-at: uint,
    metadata: (string-ascii 200)
  }
)

;; Authorized Operators (for rate updates and admin functions)
(define-map authorized-operators principal bool)

;; Liquidity Pool Balances
(define-map liquidity-pools
  uint
  {
    total-balance: uint,
    available-balance: uint,
    reserved-balance: uint,
    fee-collected: uint
  }
)

;; User Transfer Statistics
(define-map user-stats
  principal
  {
    total-sent: uint,
    total-received: uint,
    transfer-count: uint,
    last-transfer: uint
  }
)

;; Fee Structure by Transfer Type
(define-map fee-structure
  uint
  {
    base-rate: uint,
    fixed-fee: uint,
    min-fee: uint,
    max-fee: uint
  }
)

;; Private Functions
(define-private (is-authorized)
  (or (is-eq tx-sender (var-get contract-admin))
      (default-to false (map-get? authorized-operators tx-sender))
  )
)

(define-private (calculate-transfer-fee (amount uint) (transfer-type uint))
  (let (
    (fee-config (default-to 
      { base-rate: BASE-FEE-RATE, fixed-fee: u0, min-fee: u50, max-fee: u10000 }
      (map-get? fee-structure transfer-type)
    ))
    (percentage-fee (/ (* amount (get base-rate fee-config)) u10000))
    (total-fee (+ percentage-fee (get fixed-fee fee-config)))
  )
    (if (< total-fee (get min-fee fee-config))
      (get min-fee fee-config)
      (if (> total-fee (get max-fee fee-config))
        (get max-fee fee-config)
        total-fee
      )
    )
  )
)

(define-private (get-current-exchange-rate (source-currency uint) (target-currency uint))
  (if (is-eq source-currency target-currency)
    (some u1000000)  ;; 1:1 rate with 6 decimal precision
    (get rate (map-get? exchange-rates { source-currency: source-currency, target-currency: target-currency }))
  )
)

(define-private (calculate-target-amount (source-amount uint) (exchange-rate uint))
  (/ (* source-amount exchange-rate) u1000000)
)

(define-private (update-user-stats (user principal) (sent-amount uint) (received-amount uint))
  (let (
    (current-stats (default-to 
      { total-sent: u0, total-received: u0, transfer-count: u0, last-transfer: u0 }
      (map-get? user-stats user)
    ))
  )
    (map-set user-stats user {
      total-sent: (+ (get total-sent current-stats) sent-amount),
      total-received: (+ (get total-received current-stats) received-amount),
      transfer-count: (+ (get transfer-count current-stats) u1),
      last-transfer: burn-block-height
    })
  )
)

(define-private (reserve-liquidity (currency uint) (amount uint))
  (let (
    (current-pool (default-to 
      { total-balance: u0, available-balance: u0, reserved-balance: u0, fee-collected: u0 }
      (map-get? liquidity-pools currency)
    ))
  )
    (asserts! (>= (get available-balance current-pool) amount) ERR-INSUFFICIENT-LIQUIDITY)
    (map-set liquidity-pools currency {
      total-balance: (get total-balance current-pool),
      available-balance: (- (get available-balance current-pool) amount),
      reserved-balance: (+ (get reserved-balance current-pool) amount),
      fee-collected: (get fee-collected current-pool)
    })
    (ok true)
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

(define-public (add-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (map-set authorized-operators operator true)
    (print { action: "operator-added", operator: operator })
    (ok true)
  )
)

(define-public (remove-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (map-delete authorized-operators operator)
    (print { action: "operator-removed", operator: operator })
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

(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (var-set is-paused false)
    (print { action: "contract-unpaused" })
    (ok true)
  )
)

;; Public Functions - Currency and Exchange Rate Management
(define-public (add-currency (currency-id uint) (symbol (string-ascii 10)) (decimals uint) (min-transfer uint) (max-transfer uint))
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (map-set currency-info currency-id {
      symbol: symbol,
      decimals: decimals,
      is-active: true,
      min-transfer: min-transfer,
      max-transfer: max-transfer
    })
    (print { action: "currency-added", currency-id: currency-id, symbol: symbol })
    (ok true)
  )
)

(define-public (update-exchange-rate (source-currency uint) (target-currency uint) (rate uint))
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get is-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> rate u0) ERR-INVALID-AMOUNT)
    
    (map-set exchange-rates 
      { source-currency: source-currency, target-currency: target-currency }
      { rate: rate, last-updated: burn-block-height }
    )
    (print { action: "exchange-rate-updated", source-currency: source-currency, target-currency: target-currency, rate: rate })
    (ok true)
  )
)

(define-public (set-fee-structure (transfer-type uint) (base-rate uint) (fixed-fee uint) (min-fee uint) (max-fee uint))
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (map-set fee-structure transfer-type {
      base-rate: base-rate,
      fixed-fee: fixed-fee,
      min-fee: min-fee,
      max-fee: max-fee
    })
    (print { action: "fee-structure-updated", transfer-type: transfer-type })
    (ok true)
  )
)

;; Public Functions - Liquidity Management
(define-public (add-liquidity (currency uint) (amount uint))
  (begin
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (let (
      (current-pool (default-to 
        { total-balance: u0, available-balance: u0, reserved-balance: u0, fee-collected: u0 }
        (map-get? liquidity-pools currency)
      ))
    )
      (map-set liquidity-pools currency {
        total-balance: (+ (get total-balance current-pool) amount),
        available-balance: (+ (get available-balance current-pool) amount),
        reserved-balance: (get reserved-balance current-pool),
        fee-collected: (get fee-collected current-pool)
      })
    )
    (print { action: "liquidity-added", currency: currency, amount: amount })
    (ok true)
  )
)

;; Public Functions - Transfer Management
(define-public (initiate-transfer 
  (recipient principal)
  (source-currency uint)
  (target-currency uint)
  (amount uint)
  (transfer-type uint)
  (metadata (string-ascii 200))
)
  (let (
    (transfer-id (var-get next-transfer-id))
    (exchange-rate (unwrap! (get-current-exchange-rate source-currency target-currency) ERR-EXCHANGE-RATE-NOT-SET))
    (target-amount (calculate-target-amount amount exchange-rate))
    (fee-amount (calculate-transfer-fee amount transfer-type))
    (net-amount (- amount fee-amount))
    (final-target-amount (calculate-target-amount net-amount exchange-rate))
  )
    (asserts! (not (var-get is-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> amount MIN-TRANSFER-AMOUNT) ERR-MINIMUM-TRANSFER-AMOUNT)
    (asserts! (<= amount MAX-TRANSFER-AMOUNT) ERR-MAXIMUM-TRANSFER-AMOUNT)
    (asserts! (not (is-eq tx-sender recipient)) ERR-INVALID-RECIPIENT)
    
    ;; Reserve liquidity for the transfer
    (unwrap! (reserve-liquidity target-currency final-target-amount) ERR-INSUFFICIENT-LIQUIDITY)
    
    ;; Create transfer record
    (map-set transfers transfer-id {
      sender: tx-sender,
      recipient: recipient,
      source-currency: source-currency,
      target-currency: target-currency,
      source-amount: amount,
      target-amount: final-target-amount,
      exchange-rate: exchange-rate,
      transfer-type: transfer-type,
      status: STATUS-PENDING,
      fee-amount: fee-amount,
      created-at: burn-block-height,
      completed-at: none,
      expires-at: (+ burn-block-height TRANSFER-EXPIRY-BLOCKS),
      metadata: metadata
    })
    
    ;; Update statistics
    (update-user-stats tx-sender amount u0)
    (var-set next-transfer-id (+ transfer-id u1))
    (var-set total-transfers-count (+ (var-get total-transfers-count) u1))
    (var-set platform-fee-balance (+ (var-get platform-fee-balance) fee-amount))
    
    (print { 
      action: "transfer-initiated", 
      transfer-id: transfer-id,
      sender: tx-sender,
      recipient: recipient,
      amount: amount,
      target-amount: final-target-amount,
      fee: fee-amount
    })
    (ok transfer-id)
  )
)

(define-public (complete-transfer (transfer-id uint))
  (let (
    (transfer (unwrap! (map-get? transfers transfer-id) ERR-TRANSFER-NOT-FOUND))
  )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status transfer) STATUS-PENDING) ERR-TRANSFER-ALREADY-COMPLETED)
    (asserts! (<= burn-block-height (get expires-at transfer)) ERR-TRANSFER-EXPIRED)
    
    ;; Update transfer status
    (map-set transfers transfer-id 
      (merge transfer { 
        status: STATUS-COMPLETED,
        completed-at: (some burn-block-height)
      })
    )
    
    ;; Release reserved liquidity and update balances
    (let (
      (current-pool (unwrap! (map-get? liquidity-pools (get target-currency transfer)) ERR-INSUFFICIENT-LIQUIDITY))
    )
      (map-set liquidity-pools (get target-currency transfer) {
        total-balance: (- (get total-balance current-pool) (get target-amount transfer)),
        available-balance: (get available-balance current-pool),
        reserved-balance: (- (get reserved-balance current-pool) (get target-amount transfer)),
        fee-collected: (get fee-collected current-pool)
      })
    )
    
    ;; Update recipient stats
    (update-user-stats (get recipient transfer) u0 (get target-amount transfer))
    (var-set total-volume-processed (+ (var-get total-volume-processed) (get source-amount transfer)))
    
    (print { action: "transfer-completed", transfer-id: transfer-id })
    (ok true)
  )
)

(define-public (cancel-transfer (transfer-id uint))
  (let (
    (transfer (unwrap! (map-get? transfers transfer-id) ERR-TRANSFER-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender (get sender transfer)) (is-authorized)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status transfer) STATUS-PENDING) ERR-TRANSFER-ALREADY-COMPLETED)
    
    ;; Update transfer status
    (map-set transfers transfer-id 
      (merge transfer { status: STATUS-CANCELLED })
    )
    
    ;; Release reserved liquidity
    (let (
      (current-pool (unwrap! (map-get? liquidity-pools (get target-currency transfer)) ERR-INSUFFICIENT-LIQUIDITY))
    )
      (map-set liquidity-pools (get target-currency transfer) {
        total-balance: (get total-balance current-pool),
        available-balance: (+ (get available-balance current-pool) (get target-amount transfer)),
        reserved-balance: (- (get reserved-balance current-pool) (get target-amount transfer)),
        fee-collected: (get fee-collected current-pool)
      })
    )
    
    (print { action: "transfer-cancelled", transfer-id: transfer-id })
    (ok true)
  )
)

;; Public Functions - Fee Management
(define-public (withdraw-platform-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-OWNER-ONLY)
    (asserts! (<= amount (var-get platform-fee-balance)) ERR-INSUFFICIENT-BALANCE)
    
    (var-set platform-fee-balance (- (var-get platform-fee-balance) amount))
    (print { action: "platform-fees-withdrawn", amount: amount })
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-transfer-info (transfer-id uint))
  (map-get? transfers transfer-id)
)

(define-read-only (get-exchange-rate (source-currency uint) (target-currency uint))
  (get-current-exchange-rate source-currency target-currency)
)

(define-read-only (get-currency-info (currency-id uint))
  (map-get? currency-info currency-id)
)

(define-read-only (get-user-stats (user principal))
  (map-get? user-stats user)
)

(define-read-only (get-liquidity-pool (currency uint))
  (map-get? liquidity-pools currency)
)

(define-read-only (calculate-transfer-cost (amount uint) (source-currency uint) (target-currency uint) (transfer-type uint))
  (let (
    (fee (calculate-transfer-fee amount transfer-type))
    (exchange-rate-opt (get-current-exchange-rate source-currency target-currency))
  )
    (match exchange-rate-opt
      exchange-rate {
        fee: fee,
        net-amount: (- amount fee),
        target-amount: (calculate-target-amount (- amount fee) exchange-rate),
        exchange-rate: exchange-rate
      }
      { fee: fee, net-amount: u0, target-amount: u0, exchange-rate: u0 }
    )
  )
)

(define-read-only (get-platform-stats)
  {
    total-transfers: (var-get total-transfers-count),
    total-volume: (var-get total-volume-processed),
    fee-balance: (var-get platform-fee-balance),
    is-paused: (var-get is-paused)
  }
)

(define-read-only (is-operator-authorized (operator principal))
  (default-to false (map-get? authorized-operators operator))
)

;; Contract Initialization
(begin
  ;; Initialize default currencies
  (map-set currency-info CURRENCY-USD { symbol: "USD", decimals: u2, is-active: true, min-transfer: u100, max-transfer: u5000000 })
  (map-set currency-info CURRENCY-EUR { symbol: "EUR", decimals: u2, is-active: true, min-transfer: u100, max-transfer: u5000000 })
  (map-set currency-info CURRENCY-STX { symbol: "STX", decimals: u6, is-active: true, min-transfer: u1000000, max-transfer: u50000000000 })
  
  ;; Initialize default fee structures
  (map-set fee-structure TRANSFER-TYPE-ECONOMY { base-rate: u200, fixed-fee: u0, min-fee: u50, max-fee: u5000 })
  (map-set fee-structure TRANSFER-TYPE-STANDARD { base-rate: u150, fixed-fee: u200, min-fee: u100, max-fee: u10000 })
  (map-set fee-structure TRANSFER-TYPE-EXPRESS { base-rate: u100, fixed-fee: u500, min-fee: u200, max-fee: u15000 })
  
  (print { action: "remittance-core-deployed", deployer: CONTRACT-OWNER })
)

