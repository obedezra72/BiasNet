;; BiasNet - AI Bias Audit Ledger Smart Contract
;; A blockchain-based system for recording and verifying AI fairness testing results

;; =============================================================================
;; CONSTANTS
;; =============================================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-AUDITOR-NOT-CERTIFIED (err u101))
(define-constant ERR-INVALID-AUDIT-ID (err u102))
(define-constant ERR-INVALID-MODEL-ID (err u103))
(define-constant ERR-INVALID-BIAS-SCORE (err u104))
(define-constant ERR-AUDITOR-ALREADY-EXISTS (err u105))
(define-constant ERR-AUDIT-NOT-FOUND (err u106))
(define-constant ERR-INVALID-DEMOGRAPHIC-DATA (err u107))

(define-constant MAX-BIAS-SCORE u100)
(define-constant MIN-BIAS-SCORE u0)
(define-constant MAX-DEMOGRAPHICS u10)
(define-constant MAX-BIAS-SCORES u10)

;; =============================================================================
;; DATA STRUCTURES
;; =============================================================================

;; Counter for unique audit IDs
(define-data-var audit-counter uint u0)

;; Counter for unique model IDs  
(define-data-var model-counter uint u0)

;; Map to store auditor certification status and metadata
(define-map auditors principal {
  certified: bool,
  reputation-score: uint,
  total-audits: uint,
  certification-date: uint,
  specializations: (list 5 (string-ascii 30))
})

;; Map to store AI model registry information
(define-map models uint {
  name: (string-ascii 100),
  owner: principal,
  description: (string-ascii 500),
  model-type: (string-ascii 50),
  creation-date: uint,
  total-audits: uint,
  average-bias-score: uint,
  status: (string-ascii 20)
})

;; Map to store individual audit records
(define-map audit-records uint {
  model-id: uint,
  auditor: principal,
  audit-date: uint,
  bias-scores: (list 10 uint),
  demographic-breakdown: (list 5 {
    group: (string-ascii 30),
    score: uint,
    sample-size: uint
  }),
  methodology: (string-ascii 100),
  overall-score: uint,
  findings: (string-ascii 1000),
  remediation-required: bool,
  remediation-status: (string-ascii 50),
  verification-status: (string-ascii 20)
})

;; Map to track audit history per model
(define-map model-audit-history uint (list 50 uint))

;; Map to track flagged bias violations
(define-map bias-violations uint {
  audit-id: uint,
  violation-type: (string-ascii 50),
  severity: uint,
  flagged-by: principal,
  flag-date: uint,
  resolution-status: (string-ascii 30)
})

;; =============================================================================
;; PRIVATE FUNCTIONS
;; =============================================================================

;; Validate bias score is within acceptable range
(define-private (is-valid-bias-score (score uint))
  (and (>= score MIN-BIAS-SCORE) (<= score MAX-BIAS-SCORE))
)

;; Calculate average from a list of scores
(define-private (calculate-average (scores (list 10 uint)))
  (let (
    (total (fold + scores u0))
    (count (len scores))
  )
    (if (> count u0)
      (/ total count)
      u0
    )
  )
)

;; Validate demographic data structure
(define-private (is-valid-demographic-data (demographics (list 5 {group: (string-ascii 30), score: uint, sample-size: uint})))
  (let (
    (valid-scores (map is-valid-demographic-score demographics))
  )
    (fold validate-all-true valid-scores true)
  )
)

;; Helper function to validate individual demographic score
(define-private (is-valid-demographic-score (demo {group: (string-ascii 30), score: uint, sample-size: uint}))
  (and 
    (is-valid-bias-score (get score demo))
    (> (get sample-size demo) u0)
    (> (len (get group demo)) u0)
  )
)

;; Helper function for fold validation
(define-private (validate-all-true (current bool) (accumulator bool))
  (and current accumulator)
)

;; Check if auditor is certified
(define-private (is-auditor-certified (auditor principal))
  (match (map-get? auditors auditor)
    auditor-data (get certified auditor-data)
    false
  )
)

;; Update auditor statistics after successful audit
(define-private (update-auditor-stats (auditor principal))
  (match (map-get? auditors auditor)
    auditor-data
      (map-set auditors auditor (merge auditor-data {
        total-audits: (+ (get total-audits auditor-data) u1),
        reputation-score: (if (< (+ (get reputation-score auditor-data) u1) u100) (+ (get reputation-score auditor-data) u1) u100)
      }))
    false
  )
)

;; Update model statistics after audit
(define-private (update-model-stats (model-id uint) (bias-score uint))
  (match (map-get? models model-id)
    model-data 
      (let (
        (current-audits (get total-audits model-data))
        (current-avg (get average-bias-score model-data))
        (new-avg (/ (+ (* current-avg current-audits) bias-score) (+ current-audits u1)))
      )
        (map-set models model-id (merge model-data {
          total-audits: (+ current-audits u1),
          average-bias-score: new-avg
        }))
      )
    false
  )
)

;; Add audit to model history
(define-private (add-to-model-history (model-id uint) (audit-id uint))
  (let (
    (current-history (default-to (list) (map-get? model-audit-history model-id)))
    (updated-history (unwrap-panic (as-max-len? (append current-history audit-id) u50)))
  )
    (map-set model-audit-history model-id updated-history)
  )
)

;; =============================================================================
;; PUBLIC FUNCTIONS
;; =============================================================================

;; Register a new AI model in the system
(define-public (register-model 
    (name (string-ascii 100))
    (description (string-ascii 500))
    (model-type (string-ascii 50))
  )
  (let (
    (new-model-id (+ (var-get model-counter) u1))
  )
    (asserts! (> (len name) u0) ERR-INVALID-MODEL-ID)
    (map-set models new-model-id {
      name: name,
      owner: tx-sender,
      description: description,
      model-type: model-type,
      creation-date: stacks-block-height,
      total-audits: u0,
      average-bias-score: u0,
      status: "active"
    })
    (var-set model-counter new-model-id)
    (ok new-model-id)
  )
)

;; Certify an auditor to perform bias audits
(define-public (certify-auditor 
    (auditor principal)
    (specializations (list 5 (string-ascii 30)))
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? auditors auditor)) ERR-AUDITOR-ALREADY-EXISTS)
    (map-set auditors auditor {
      certified: true,
      reputation-score: u50,
      total-audits: u0,
      certification-date: stacks-block-height,
      specializations: specializations
    })
    (ok true)
  )
)

;; Revoke auditor certification
(define-public (revoke-auditor-certification (auditor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? auditors auditor)
      auditor-data
        (begin
          (map-set auditors auditor (merge auditor-data {certified: false}))
          (ok true)
        )
      ERR-AUDITOR-NOT-CERTIFIED
    )
  )
)

;; Submit a comprehensive bias audit result
(define-public (submit-audit-result
    (model-id uint)
    (bias-scores (list 10 uint))
    (demographic-breakdown (list 5 {group: (string-ascii 30), score: uint, sample-size: uint}))
    (methodology (string-ascii 100))
    (findings (string-ascii 1000))
    (remediation-required bool)
  )
  (let (
    (audit-id (+ (var-get audit-counter) u1))
    (overall-score (calculate-average bias-scores))
  )
    ;; Validation checks
    (asserts! (is-auditor-certified tx-sender) ERR-AUDITOR-NOT-CERTIFIED)
    (asserts! (is-some (map-get? models model-id)) ERR-INVALID-MODEL-ID)
    (asserts! (> (len bias-scores) u0) ERR-INVALID-BIAS-SCORE)
    (asserts! (is-valid-demographic-data demographic-breakdown) ERR-INVALID-DEMOGRAPHIC-DATA)
    (asserts! (> (len methodology) u0) ERR-INVALID-AUDIT-ID)
    
    ;; Validate all bias scores
    (asserts! (fold validate-all-true (map is-valid-bias-score bias-scores) true) ERR-INVALID-BIAS-SCORE)
    
    ;; Store the audit record
    (map-set audit-records audit-id {
      model-id: model-id,
      auditor: tx-sender,
      audit-date: stacks-block-height,
      bias-scores: bias-scores,
      demographic-breakdown: demographic-breakdown,
      methodology: methodology,
      overall-score: overall-score,
      findings: findings,
      remediation-required: remediation-required,
      remediation-status: (if remediation-required "pending" "none"),
      verification-status: "pending"
    })
    
    ;; Update counters and statistics
    (var-set audit-counter audit-id)
    (update-auditor-stats tx-sender)
    (update-model-stats model-id overall-score)
    (add-to-model-history model-id audit-id)
    
    ;; Auto-flag severe bias violations
    (if (< overall-score u30)
      (map-set bias-violations audit-id {
        audit-id: audit-id,
        violation-type: "severe-bias",
        severity: u3,
        flagged-by: tx-sender,
        flag-date: stacks-block-height,
        resolution-status: "pending"
      })
      true
    )
    
    (ok audit-id)
  )
)

;; Flag a bias violation for review
(define-public (flag-bias-violation 
    (audit-id uint)
    (violation-type (string-ascii 50))
    (severity uint)
    (description (string-ascii 200))
  )
  (begin
    (asserts! (is-auditor-certified tx-sender) ERR-AUDITOR-NOT-CERTIFIED)
    (asserts! (is-some (map-get? audit-records audit-id)) ERR-AUDIT-NOT-FOUND)
    (asserts! (and (>= severity u1) (<= severity u3)) ERR-INVALID-BIAS-SCORE)
    
    (map-set bias-violations audit-id {
      audit-id: audit-id,
      violation-type: violation-type,
      severity: severity,
      flagged-by: tx-sender,
      flag-date: stacks-block-height,
      resolution-status: "pending"
    })
    
    (ok true)
  )
)

;; Update remediation status for an audit
(define-public (update-remediation-status 
    (audit-id uint)
    (new-status (string-ascii 50))
  )
  (begin
    (match (map-get? audit-records audit-id)
      audit-data
        (begin
          (asserts! (or (is-eq tx-sender (get auditor audit-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
          (map-set audit-records audit-id (merge audit-data {
            remediation-status: new-status
          }))
          (ok true)
        )
      ERR-AUDIT-NOT-FOUND
    )
  )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS  
;; =============================================================================

;; Get audit record by ID
(define-read-only (get-audit-by-id (audit-id uint))
  (map-get? audit-records audit-id)
)

;; Get auditor certification status and stats
(define-read-only (get-auditor-status (auditor principal))
  (map-get? auditors auditor)
)

;; Get model information and statistics
(define-read-only (get-model-info (model-id uint))
  (map-get? models model-id)
)

;; Get audit history for a specific model
(define-read-only (get-model-audit-history (model-id uint))
  (map-get? model-audit-history model-id)
)

;; Get bias violation details
(define-read-only (get-bias-violation (audit-id uint))
  (map-get? bias-violations audit-id)
)

;; Get total number of audits in the system
(define-read-only (get-total-audits)
  (var-get audit-counter)
)

;; Get total number of registered models
(define-read-only (get-total-models)
  (var-get model-counter)
)

;; Check if a model exists
(define-read-only (model-exists (model-id uint))
  (is-some (map-get? models model-id))
)

;; Get aggregate bias metrics for a model
(define-read-only (get-model-bias-metrics (model-id uint))
  (match (map-get? models model-id)
    model-data (some {
      average-bias-score: (get average-bias-score model-data),
      total-audits: (get total-audits model-data),
      model-status: (get status model-data)
    })
    none
  )
)

