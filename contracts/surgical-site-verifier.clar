;; Surgical Site Verifier Contract
;; Verify surgical site marking, conduct pre-operative time-outs, confirm patient identity,
;; prevent wrong-site surgery, and ensure safety protocols

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-procedure (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-not-found (err u104))
(define-constant err-incomplete-verification (err u105))
(define-constant err-timeout-not-conducted (err u106))
(define-constant err-marking-not-verified (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var procedure-counter uint u0)
(define-data-var verification-counter uint u0)
(define-data-var timeout-counter uint u0)

;; Data Maps
(define-map authorized-personnel principal bool)

(define-map surgical-procedures
  uint
  {
    patient-id: (string-ascii 50),
    patient-name: (string-ascii 100),
    procedure-type: (string-ascii 100),
    surgical-site: (string-ascii 100),
    scheduled-date: uint,
    surgeon: principal,
    status: (string-ascii 20),
    created-at: uint
  }
)

(define-map site-markings
  uint
  {
    procedure-id: uint,
    marking-method: (string-ascii 50),
    marking-location: (string-ascii 100),
    marked-by: principal,
    verified-by: principal,
    marking-timestamp: uint,
    verification-timestamp: uint,
    is-verified: bool
  }
)

(define-map timeout-records
  uint
  {
    procedure-id: uint,
    patient-verified: bool,
    site-verified: bool,
    procedure-verified: bool,
    consent-verified: bool,
    team-members: (list 10 principal),
    conducted-by: principal,
    timeout-timestamp: uint,
    notes: (string-ascii 200)
  }
)

(define-map patient-identifications
  uint
  {
    procedure-id: uint,
    identifier-one: (string-ascii 50),
    identifier-two: (string-ascii 50),
    verified-by: principal,
    verification-method: (string-ascii 50),
    verification-timestamp: uint,
    is-confirmed: bool
  }
)

(define-map safety-issues
  uint
  {
    procedure-id: uint,
    issue-type: (string-ascii 50),
    description: (string-ascii 300),
    reported-by: principal,
    severity: (string-ascii 20),
    resolved: bool,
    reported-at: uint
  }
)

(define-map procedure-verification-status
  uint
  {
    marking-complete: bool,
    timeout-complete: bool,
    identity-complete: bool,
    all-checks-complete: bool,
    cleared-for-surgery: bool
  }
)

;; Authorization Functions
(define-public (add-authorized-personnel (person principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-personnel person true))
  )
)

(define-public (remove-authorized-personnel (person principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-personnel person false))
  )
)

(define-read-only (is-authorized (person principal))
  (default-to false (map-get? authorized-personnel person))
)

;; Procedure Registration
(define-public (register-procedure
  (patient-id (string-ascii 50))
  (patient-name (string-ascii 100))
  (procedure-type (string-ascii 100))
  (surgical-site (string-ascii 100))
  (scheduled-date uint)
  (surgeon principal))
  (let
    (
      (procedure-id (+ (var-get procedure-counter) u1))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (map-set surgical-procedures procedure-id {
      patient-id: patient-id,
      patient-name: patient-name,
      procedure-type: procedure-type,
      surgical-site: surgical-site,
      scheduled-date: scheduled-date,
      surgeon: surgeon,
      status: "scheduled",
      created-at: block-height
    })
    (map-set procedure-verification-status procedure-id {
      marking-complete: false,
      timeout-complete: false,
      identity-complete: false,
      all-checks-complete: false,
      cleared-for-surgery: false
    })
    (var-set procedure-counter procedure-id)
    (ok procedure-id)
  )
)

;; Surgical Site Marking
(define-public (register-surgical-marking
  (procedure-id uint)
  (marking-method (string-ascii 50))
  (marking-location (string-ascii 100)))
  (let
    (
      (procedure (unwrap! (map-get? surgical-procedures procedure-id) err-not-found))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (map-set site-markings procedure-id {
      procedure-id: procedure-id,
      marking-method: marking-method,
      marking-location: marking-location,
      marked-by: tx-sender,
      verified-by: tx-sender,
      marking-timestamp: block-height,
      verification-timestamp: u0,
      is-verified: false
    })
    (ok true)
  )
)

(define-public (verify-surgical-marking (procedure-id uint))
  (let
    (
      (marking (unwrap! (map-get? site-markings procedure-id) err-not-found))
      (verif-status (unwrap! (map-get? procedure-verification-status procedure-id) err-not-found))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (not (is-eq (get marked-by marking) tx-sender)) err-not-authorized)
    (map-set site-markings procedure-id
      (merge marking {
        verified-by: tx-sender,
        verification-timestamp: block-height,
        is-verified: true
      })
    )
    (map-set procedure-verification-status procedure-id
      (merge verif-status { marking-complete: true })
    )
    (ok true)
  )
)

;; Patient Identity Verification
(define-public (verify-patient-identity
  (procedure-id uint)
  (identifier-one (string-ascii 50))
  (identifier-two (string-ascii 50))
  (verification-method (string-ascii 50)))
  (let
    (
      (procedure (unwrap! (map-get? surgical-procedures procedure-id) err-not-found))
      (verif-status (unwrap! (map-get? procedure-verification-status procedure-id) err-not-found))
      (identity-id (+ (var-get verification-counter) u1))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (map-set patient-identifications identity-id {
      procedure-id: procedure-id,
      identifier-one: identifier-one,
      identifier-two: identifier-two,
      verified-by: tx-sender,
      verification-method: verification-method,
      verification-timestamp: block-height,
      is-confirmed: true
    })
    (map-set procedure-verification-status procedure-id
      (merge verif-status { identity-complete: true })
    )
    (var-set verification-counter identity-id)
    (ok identity-id)
  )
)

;; Pre-operative Time-out
(define-public (conduct-timeout
  (procedure-id uint)
  (team-members (list 10 principal))
  (notes (string-ascii 200)))
  (let
    (
      (procedure (unwrap! (map-get? surgical-procedures procedure-id) err-not-found))
      (verif-status (unwrap! (map-get? procedure-verification-status procedure-id) err-not-found))
      (marking (unwrap! (map-get? site-markings procedure-id) err-not-found))
      (timeout-id (+ (var-get timeout-counter) u1))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (get is-verified marking) err-marking-not-verified)
    (map-set timeout-records timeout-id {
      procedure-id: procedure-id,
      patient-verified: true,
      site-verified: true,
      procedure-verified: true,
      consent-verified: true,
      team-members: team-members,
      conducted-by: tx-sender,
      timeout-timestamp: block-height,
      notes: notes
    })
    (map-set procedure-verification-status procedure-id
      (merge verif-status { timeout-complete: true })
    )
    (var-set timeout-counter timeout-id)
    (ok timeout-id)
  )
)

;; Complete Verification
(define-public (complete-verification (procedure-id uint))
  (let
    (
      (verif-status (unwrap! (map-get? procedure-verification-status procedure-id) err-not-found))
      (procedure (unwrap! (map-get? surgical-procedures procedure-id) err-not-found))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (get marking-complete verif-status) err-incomplete-verification)
    (asserts! (get timeout-complete verif-status) err-incomplete-verification)
    (asserts! (get identity-complete verif-status) err-incomplete-verification)
    (map-set procedure-verification-status procedure-id
      (merge verif-status {
        all-checks-complete: true,
        cleared-for-surgery: true
      })
    )
    (map-set surgical-procedures procedure-id
      (merge procedure { status: "cleared" })
    )
    (ok true)
  )
)

;; Report Safety Issue
(define-public (report-safety-issue
  (procedure-id uint)
  (issue-type (string-ascii 50))
  (description (string-ascii 300))
  (severity (string-ascii 20)))
  (let
    (
      (issue-id (+ (var-get verification-counter) u1))
      (procedure (unwrap! (map-get? surgical-procedures procedure-id) err-not-found))
    )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (map-set safety-issues issue-id {
      procedure-id: procedure-id,
      issue-type: issue-type,
      description: description,
      reported-by: tx-sender,
      severity: severity,
      resolved: false,
      reported-at: block-height
    })
    (map-set surgical-procedures procedure-id
      (merge procedure { status: "hold" })
    )
    (ok issue-id)
  )
)

;; Read-only Functions
(define-read-only (get-procedure (procedure-id uint))
  (map-get? surgical-procedures procedure-id)
)

(define-read-only (get-marking-status (procedure-id uint))
  (map-get? site-markings procedure-id)
)

(define-read-only (get-timeout-details (timeout-id uint))
  (map-get? timeout-records timeout-id)
)

(define-read-only (get-verification-status (procedure-id uint))
  (map-get? procedure-verification-status procedure-id)
)

(define-read-only (get-patient-identification (identity-id uint))
  (map-get? patient-identifications identity-id)
)

(define-read-only (get-safety-issue (issue-id uint))
  (map-get? safety-issues issue-id)
)

(define-read-only (get-procedure-counter)
  (ok (var-get procedure-counter))
)

(define-read-only (is-cleared-for-surgery (procedure-id uint))
  (match (map-get? procedure-verification-status procedure-id)
    verif-status (ok (get cleared-for-surgery verif-status))
    (ok false)
  )
)

;; Initialize contract owner as authorized
(map-set authorized-personnel contract-owner true)


;; title: surgical-site-verifier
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

