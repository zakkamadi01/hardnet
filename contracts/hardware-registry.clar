;; HardNet - Tokenized Open-Source Hardware Registry
;; A comprehensive system for immutable design ownership and licensing

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_DESIGN_NOT_FOUND (err u404))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))
(define-constant ERR_INVALID_RATING (err u422))
(define-constant ERR_SELF_RATING (err u423))
(define-constant MAX_DESCRIPTION_LENGTH u500)
(define-constant MAX_URL_LENGTH u200)
(define-constant MAX_LICENSE_LENGTH u100)
(define-constant MIN_PRICE u1)
(define-constant MAX_RATING u5)
(define-constant MIN_RATING u1)

;; Data Variables
(define-data-var design-id-counter uint u0)
(define-data-var total-designs uint u0)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee

;; Data Structures
(define-map design-registry uint {
    name: (string-ascii 64),
    description: (string-ascii 500),
    creator: principal,
    current-owner: principal,
    creation-block: uint,
    last-updated: uint,
    documentation-url: (string-ascii 200),
    repository-url: (string-ascii 200),
    license-type: (string-ascii 100),
    price: uint,
    is-active: bool,
    version: uint,
    category: (string-ascii 50),
    total-downloads: uint,
    total-ratings: uint,
    average-rating: uint
})

(define-map design-ownership uint principal)
(define-map user-designs principal (list 100 uint))
(define-map design-licenses uint {
    license-name: (string-ascii 100),
    commercial-use: bool,
    modification-allowed: bool,
    distribution-allowed: bool,
    attribution-required: bool,
    custom-terms: (string-ascii 300)
})

(define-map user-reputation principal {
    total-designs: uint,
    total-downloads: uint,
    total-ratings-received: uint,
    average-rating: uint,
    reputation-score: uint,
    is-verified: bool
})

(define-map design-ratings { design-id: uint, rater: principal } {
    rating: uint,
    review: (string-ascii 200),
    block-height: uint
})

(define-map design-access uint (list 50 principal))
(define-map user-permissions { design-id: uint, user: principal } {
    can-view: bool,
    can-download: bool,
    can-modify: bool,
    granted-by: principal,
    granted-at: uint
})

(define-map design-versions uint (list 20 uint))
(define-map version-history uint {
    parent-design: uint,
    version-number: uint,
    changes-description: (string-ascii 300),
    created-at: uint,
    creator: principal
})

;; Read-only functions
(define-read-only (get-design-info (design-id uint))
  (map-get? design-registry design-id)
)

(define-read-only (get-design-owner (design-id uint))
  (map-get? design-ownership design-id)
)

(define-read-only (get-user-designs (user principal))
  (default-to (list) (map-get? user-designs user))
)

(define-read-only (get-design-license (design-id uint))
  (map-get? design-licenses design-id)
)

(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation user)
)

(define-read-only (get-design-rating (design-id uint) (rater principal))
  (map-get? design-ratings { design-id: design-id, rater: rater })
)

(define-read-only (get-user-permissions (design-id uint) (user principal))
  (map-get? user-permissions { design-id: design-id, user: user })
)

(define-read-only (get-design-versions (design-id uint))
  (map-get? design-versions design-id)
)

(define-read-only (get-version-info (version-id uint))
  (map-get? version-history version-id)
)

(define-read-only (get-total-designs)
  (var-get total-designs)
)

(define-read-only (get-next-design-id)
  (+ (var-get design-id-counter) u1)
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (is-design-owner (design-id uint) (user principal))
  (match (get-design-owner design-id)
    owner (is-eq owner user)
    false
  )
)

(define-read-only (can-user-access (design-id uint) (user principal))
  (or 
    (is-design-owner design-id user)
    (match (get-user-permissions design-id user)
      permissions (get can-view permissions)
      false
    )
  )
)

;; Private functions
(define-private (increment-design-counter)
  (let ((current-id (var-get design-id-counter)))
    (var-set design-id-counter (+ current-id u1))
    (+ current-id u1)
  )
)

(define-private (validate-input (name (string-ascii 64)) (description (string-ascii 500)) (url (string-ascii 200)))
  (and 
    (> (len name) u0)
    (> (len description) u0)
    (<= (len description) MAX_DESCRIPTION_LENGTH)
    (<= (len url) MAX_URL_LENGTH)
  )
)

(define-private (update-user-reputation (user principal) (increment-designs bool) (increment-downloads bool))
  (let (
    (current-rep (default-to 
      { total-designs: u0, total-downloads: u0, total-ratings-received: u0, 
        average-rating: u0, reputation-score: u0, is-verified: false }
      (get-user-reputation user)
    ))
  )
    (map-set user-reputation user {
      total-designs: (if increment-designs (+ (get total-designs current-rep) u1) (get total-designs current-rep)),
      total-downloads: (if increment-downloads (+ (get total-downloads current-rep) u1) (get total-downloads current-rep)),
      total-ratings-received: (get total-ratings-received current-rep),
      average-rating: (get average-rating current-rep),
      reputation-score: (+ (get reputation-score current-rep) (if increment-designs u10 u0) (if increment-downloads u1 u0)),
      is-verified: (get is-verified current-rep)
    })
  )
)

(define-private (calculate-design-rating (design-id uint))
  (let (
    (design-info (unwrap! (get-design-info design-id) (err u404)))
    (total-ratings (get total-ratings design-info))
  )
    (if (> total-ratings u0)
      (ok (get average-rating design-info))
      (ok u0)
    )
  )
)

;; Public functions
(define-public (register-design 
    (name (string-ascii 64))
    (description (string-ascii 500))
    (documentation-url (string-ascii 200))
    (repository-url (string-ascii 200))
    (license-type (string-ascii 100))
    (price uint)
    (category (string-ascii 50))
  )
  (let (
    (design-id (increment-design-counter))
    (current-block stacks-block-height)
  )
    (asserts! (validate-input name description documentation-url) ERR_INVALID_INPUT)
    (asserts! (>= price MIN_PRICE) ERR_INVALID_INPUT)
    (asserts! (<= (len license-type) MAX_LICENSE_LENGTH) ERR_INVALID_INPUT)
    
    ;; Register the design
    (map-set design-registry design-id {
      name: name,
      description: description,
      creator: tx-sender,
      current-owner: tx-sender,
      creation-block: current-block,
      last-updated: current-block,
      documentation-url: documentation-url,
      repository-url: repository-url,
      license-type: license-type,
      price: price,
      is-active: true,
      version: u1,
      category: category,
      total-downloads: u0,
      total-ratings: u0,
      average-rating: u0
    })
    
    ;; Set ownership
    (map-set design-ownership design-id tx-sender)
    
    ;; Update user's design list
    (let (
      (current-designs (get-user-designs tx-sender))
    )
      (map-set user-designs tx-sender (unwrap! (as-max-len? (append current-designs design-id) u100) ERR_INVALID_INPUT))
    )
    
    ;; Update counters and reputation
    (var-set total-designs (+ (var-get total-designs) u1))
    (update-user-reputation tx-sender true false)
    
    (ok design-id)
  )
)

(define-public (update-design 
    (design-id uint)
    (description (string-ascii 500))
    (documentation-url (string-ascii 200))
    (repository-url (string-ascii 200))
    (price uint)
  )
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    (asserts! (validate-input (get name design-info) description documentation-url) ERR_INVALID_INPUT)
    (asserts! (>= price MIN_PRICE) ERR_INVALID_INPUT)
    
    (map-set design-registry design-id (merge design-info {
      description: description,
      documentation-url: documentation-url,
      repository-url: repository-url,
      price: price,
      last-updated: stacks-block-height,
      version: (+ (get version design-info) u1)
    }))
    
    (ok true)
  )
)

(define-public (transfer-ownership (design-id uint) (new-owner principal))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (begin
      (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
      (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
      (asserts! (not (is-eq tx-sender new-owner)) ERR_INVALID_INPUT)
      
      ;; Update ownership
      (map-set design-ownership design-id new-owner)
      (map-set design-registry design-id (merge design-info {
        current-owner: new-owner,
        last-updated: stacks-block-height
      }))
      
      (ok true)
    )
  )
)

(define-public (set-license 
    (design-id uint)
    (license-name (string-ascii 100))
    (commercial-use bool)
    (modification-allowed bool)
    (distribution-allowed bool)
    (attribution-required bool)
    (custom-terms (string-ascii 300))
  )
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    
    (map-set design-licenses design-id {
      license-name: license-name,
      commercial-use: commercial-use,
      modification-allowed: modification-allowed,
      distribution-allowed: distribution-allowed,
      attribution-required: attribution-required,
      custom-terms: custom-terms
    })
    
    (ok true)
  )
)

(define-public (grant-access (design-id uint) (user principal) (can-view bool) (can-download bool) (can-modify bool))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    
    (map-set user-permissions { design-id: design-id, user: user } {
      can-view: can-view,
      can-download: can-download,
      can-modify: can-modify,
      granted-by: tx-sender,
      granted-at: stacks-block-height
    })
    
    (ok true)
  )
)

(define-public (revoke-access (design-id uint) (user principal))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    
    (map-delete user-permissions { design-id: design-id, user: user })
    
    (ok true)
  )
)

(define-public (rate-design (design-id uint) (rating uint) (review (string-ascii 200)))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
    (design-owner (unwrap! (get-design-owner design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    (asserts! (and (>= rating MIN_RATING) (<= rating MAX_RATING)) ERR_INVALID_RATING)
    (asserts! (not (is-eq tx-sender design-owner)) ERR_SELF_RATING)
    (asserts! (can-user-access design-id tx-sender) ERR_NOT_AUTHORIZED)
    
    ;; Check if user has already rated this design
    (let (
      (existing-rating (get-design-rating design-id tx-sender))
      (is-new-rating (is-none existing-rating))
    )
      ;; Store the rating
      (map-set design-ratings { design-id: design-id, rater: tx-sender } {
        rating: rating,
        review: review,
        block-height: stacks-block-height
      })
      
      ;; Update design rating statistics
      (let (
        (total-ratings (if is-new-rating (+ (get total-ratings design-info) u1) (get total-ratings design-info)))
        (current-average (get average-rating design-info))
        (new-average (if is-new-rating 
          (/ (+ (* current-average (get total-ratings design-info)) rating) total-ratings)
          current-average)) ;; For simplicity, don't recalculate when updating existing rating
      )
        (map-set design-registry design-id (merge design-info {
          total-ratings: total-ratings,
          average-rating: new-average,
          last-updated: stacks-block-height
        }))
      )
      
      (ok true)
    )
  )
)

(define-public (download-design (design-id uint))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    (asserts! (can-user-access design-id tx-sender) ERR_NOT_AUTHORIZED)
    
    ;; Update download count
    (map-set design-registry design-id (merge design-info {
      total-downloads: (+ (get total-downloads design-info) u1),
      last-updated: stacks-block-height
    }))
    
    ;; Update owner reputation
    (update-user-reputation (get current-owner design-info) false true)
    
    (ok true)
  )
)

(define-public (deactivate-design (design-id uint))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active design-info) ERR_DESIGN_NOT_FOUND)
    
    (map-set design-registry design-id (merge design-info {
      is-active: false,
      last-updated: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (reactivate-design (design-id uint))
  (let (
    (design-info (unwrap! (get-design-info design-id) ERR_DESIGN_NOT_FOUND))
  )
    (asserts! (is-design-owner design-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (not (get is-active design-info)) ERR_INVALID_INPUT)
    
    (map-set design-registry design-id (merge design-info {
      is-active: true,
      last-updated: stacks-block-height
    }))
    
    (ok true)
  )
)

;; Admin functions
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-fee u25) ERR_INVALID_INPUT) ;; Max 25% fee
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (verify-user (user principal))
  (let (
    (current-rep (default-to 
      { total-designs: u0, total-downloads: u0, total-ratings-received: u0, 
        average-rating: u0, reputation-score: u0, is-verified: false }
      (get-user-reputation user)
    ))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set user-reputation user (merge current-rep {
      is-verified: true
    }))
    
    (ok true)
  )
)

;; title: hardware-registry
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

