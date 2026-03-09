;; Vehicle Maintenance Records System
;; A blockchain-based system for immutable vehicle service and repair logging

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-invalid-vin (err u105))
(define-constant err-invalid-service-type (err u106))
(define-constant err-invalid-mileage (err u107))

;; Service type constants
(define-constant service-type-routine u1)
(define-constant service-type-repair u2)
(define-constant service-type-inspection u3)
(define-constant service-type-recall u4)
(define-constant service-type-emergency u5)

;; Data Variables
(define-data-var total-vehicles uint u0)
(define-data-var total-service-records uint u0)

;; Vehicle data structure
(define-map vehicles
  { vin: (string-ascii 17) }
  {
    owner: principal,
    make: (string-ascii 50),
    model: (string-ascii 50),
    year: uint,
    color: (string-ascii 30),
    registration-date: uint,
    current-mileage: uint,
    total-service-records: uint,
    is-active: bool
  }
)

;; Service record data structure
(define-map service-records
  { record-id: uint }
  {
    vin: (string-ascii 17),
    service-date: uint,
    service-provider: principal,
    service-type: uint,
    mileage: uint,
    description: (string-ascii 500),
    parts-replaced: (string-ascii 300),
    labor-hours: uint,
    cost: uint,
    is-verified: bool,
    verified-by: (optional principal),
    notes: (string-ascii 200)
  }
)

;; Map to track service records by VIN
(define-map vehicle-service-index
  { vin: (string-ascii 17), service-index: uint }
  { record-id: uint }
)

;; Ownership history tracking
(define-map ownership-history
  { vin: (string-ascii 17), transfer-index: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transfer-date: uint,
    transfer-mileage: uint
  }
)

;; Track total ownership transfers per vehicle
(define-map vehicle-transfer-count
  { vin: (string-ascii 17) }
  { count: uint }
)

;; Service provider reputation tracking
(define-map service-provider-stats
  { provider: principal }
  {
    total-services: uint,
    verified-services: uint,
    first-service-date: uint,
    last-service-date: uint
  }
)

;; Private Functions

(define-private (is-valid-service-type (service-type uint))
  (or
    (is-eq service-type service-type-routine)
    (or
      (is-eq service-type service-type-repair)
      (or
        (is-eq service-type service-type-inspection)
        (or
          (is-eq service-type service-type-recall)
          (is-eq service-type service-type-emergency)
        )
      )
    )
  )
)

(define-private (increment-vehicle-count)
  (var-set total-vehicles (+ (var-get total-vehicles) u1))
)

(define-private (increment-service-count)
  (var-set total-service-records (+ (var-get total-service-records) u1))
)

;; Public Functions

;; Register a new vehicle
(define-public (register-vehicle 
    (vin (string-ascii 17))
    (make (string-ascii 50))
    (model (string-ascii 50))
    (year uint)
    (color (string-ascii 30))
    (initial-mileage uint))
  (let
    (
      (existing-vehicle (map-get? vehicles { vin: vin }))
    )
    (asserts! (is-none existing-vehicle) err-already-exists)
    (asserts! (> (len vin) u0) err-invalid-vin)
    (asserts! (> year u1900) err-invalid-input)
    (asserts! (<= year u2100) err-invalid-input)
    
    (map-set vehicles
      { vin: vin }
      {
        owner: tx-sender,
        make: make,
        model: model,
        year: year,
        color: color,
        registration-date: stacks-block-height,
        current-mileage: initial-mileage,
        total-service-records: u0,
        is-active: true
      }
    )
    
    (map-set vehicle-transfer-count
      { vin: vin }
      { count: u0 }
    )
    
    (increment-vehicle-count)
    (ok true)
  )
)

;; Add a service record
(define-public (add-service-record
    (vin (string-ascii 17))
    (service-type uint)
    (mileage uint)
    (description (string-ascii 500))
    (parts-replaced (string-ascii 300))
    (labor-hours uint)
    (cost uint)
    (notes (string-ascii 200)))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
      (current-record-id (var-get total-service-records))
      (vehicle-service-count (get total-service-records vehicle))
      (provider-stats (default-to 
        { total-services: u0, verified-services: u0, first-service-date: stacks-block-height, last-service-date: stacks-block-height }
        (map-get? service-provider-stats { provider: tx-sender })))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (asserts! (is-valid-service-type service-type) err-invalid-service-type)
    (asserts! (>= mileage (get current-mileage vehicle)) err-invalid-mileage)
    
    (map-set service-records
      { record-id: current-record-id }
      {
        vin: vin,
        service-date: stacks-block-height,
        service-provider: tx-sender,
        service-type: service-type,
        mileage: mileage,
        description: description,
        parts-replaced: parts-replaced,
        labor-hours: labor-hours,
        cost: cost,
        is-verified: false,
        verified-by: none,
        notes: notes
      }
    )
    
    (map-set vehicle-service-index
      { vin: vin, service-index: vehicle-service-count }
      { record-id: current-record-id }
    )
    
    (map-set vehicles
      { vin: vin }
      (merge vehicle {
        current-mileage: mileage,
        total-service-records: (+ vehicle-service-count u1)
      })
    )
    
    (map-set service-provider-stats
      { provider: tx-sender }
      (merge provider-stats {
        total-services: (+ (get total-services provider-stats) u1),
        last-service-date: stacks-block-height
      })
    )
    
    (increment-service-count)
    (ok current-record-id)
  )
)

;; Transfer vehicle ownership
(define-public (transfer-ownership
    (vin (string-ascii 17))
    (new-owner principal)
    (transfer-mileage uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
      (transfer-count-data (unwrap! (map-get? vehicle-transfer-count { vin: vin }) err-not-found))
      (current-transfer-count (get count transfer-count-data))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (asserts! (not (is-eq new-owner tx-sender)) err-invalid-input)
    (asserts! (>= transfer-mileage (get current-mileage vehicle)) err-invalid-mileage)
    
    (map-set ownership-history
      { vin: vin, transfer-index: current-transfer-count }
      {
        previous-owner: tx-sender,
        new-owner: new-owner,
        transfer-date: stacks-block-height,
        transfer-mileage: transfer-mileage
      }
    )
    
    (map-set vehicle-transfer-count
      { vin: vin }
      { count: (+ current-transfer-count u1) }
    )
    
    (map-set vehicles
      { vin: vin }
      (merge vehicle {
        owner: new-owner,
        current-mileage: transfer-mileage
      })
    )
    
    (ok true)
  )
)

;; Verify a service record (by service provider)
(define-public (verify-service (record-id uint))
  (let
    (
      (service-record (unwrap! (map-get? service-records { record-id: record-id }) err-not-found))
      (provider-stats (unwrap! (map-get? service-provider-stats { provider: tx-sender }) err-not-found))
    )
    (asserts! (is-eq (get service-provider service-record) tx-sender) err-unauthorized)
    (asserts! (not (get is-verified service-record)) err-already-exists)
    
    (map-set service-records
      { record-id: record-id }
      (merge service-record {
        is-verified: true,
        verified-by: (some tx-sender)
      })
    )
    
    (map-set service-provider-stats
      { provider: tx-sender }
      (merge provider-stats {
        verified-services: (+ (get verified-services provider-stats) u1)
      })
    )
    
    (ok true)
  )
)

;; Deactivate a vehicle (e.g., totaled, scrapped)
(define-public (deactivate-vehicle (vin (string-ascii 17)))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    
    (map-set vehicles
      { vin: vin }
      (merge vehicle { is-active: false })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-vehicle-info (vin (string-ascii 17)))
  (ok (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
)

(define-read-only (get-service-record (record-id uint))
  (ok (unwrap! (map-get? service-records { record-id: record-id }) err-not-found))
)

(define-read-only (get-vehicle-service-count (vin (string-ascii 17)))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
    )
    (ok (get total-service-records vehicle))
  )
)

(define-read-only (get-service-by-index (vin (string-ascii 17)) (service-index uint))
  (let
    (
      (index-data (unwrap! (map-get? vehicle-service-index { vin: vin, service-index: service-index }) err-not-found))
      (record-id (get record-id index-data))
    )
    (ok (unwrap! (map-get? service-records { record-id: record-id }) err-not-found))
  )
)

(define-read-only (get-ownership-history (vin (string-ascii 17)) (transfer-index uint))
  (ok (unwrap! (map-get? ownership-history { vin: vin, transfer-index: transfer-index }) err-not-found))
)

(define-read-only (get-total-transfers (vin (string-ascii 17)))
  (let
    (
      (transfer-data (unwrap! (map-get? vehicle-transfer-count { vin: vin }) err-not-found))
    )
    (ok (get count transfer-data))
  )
)

(define-read-only (get-provider-stats (provider principal))
  (ok (unwrap! (map-get? service-provider-stats { provider: provider }) err-not-found))
)

(define-read-only (get-total-vehicles)
  (ok (var-get total-vehicles))
)

(define-read-only (get-total-service-records)
  (ok (var-get total-service-records))
)

(define-read-only (is-vehicle-owner (vin (string-ascii 17)) (address principal))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vin: vin }) err-not-found))
    )
    (ok (is-eq (get owner vehicle) address))
  )
)

;; title: vehicle-maintenance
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

