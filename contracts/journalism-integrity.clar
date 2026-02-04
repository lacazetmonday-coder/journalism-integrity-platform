;; Journalism Integrity Rating Platform
;; A blockchain platform for rewarding verified, fact-checked reporting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-not-registered (err u103))
(define-constant err-invalid-article (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-insufficient-balance (err u106))
(define-constant err-invalid-rating (err u107))
(define-constant err-article-not-found (err u108))
(define-constant err-no-rewards (err u109))
(define-constant err-already-staked (err u110))
(define-constant err-stake-not-found (err u111))
(define-constant err-invalid-role (err u112))
(define-constant err-reward-failed (err u113))

;; User roles
(define-constant role-journalist u1)
(define-constant role-fact-checker u2)
(define-constant role-reader u3)

;; Reward constants
(define-constant base-article-reward u1000)
(define-constant verification-reward u500)
(define-constant rating-reward u100)
(define-constant reputation-multiplier u10)

;; Data Variables
(define-data-var article-counter uint u0)
(define-data-var total-platform-rewards uint u0)
(define-data-var platform-active bool true)

;; Data Maps

;; User profile tracking
(define-map users
  principal
  {
    role: uint,
    reputation: uint,
    articles-submitted: uint,
    verifications-completed: uint,
    ratings-given: uint,
    total-earned: uint,
    registration-height: uint
  }
)

;; Fact-checker authorization
(define-map authorized-fact-checkers principal bool)

;; Article data storage
(define-map articles
  uint
  {
    author: principal,
    title: (string-ascii 256),
    content-hash: (string-ascii 64),
    category: (string-ascii 64),
    submission-height: uint,
    verification-count: uint,
    total-integrity-score: uint,
    total-stakes: uint,
    reward-pool: uint,
    verified: bool
  }
)

;; Verification records
(define-map verifications
  { article-id: uint, verifier: principal }
  {
    integrity-score: uint,
    verification-height: uint,
    comments-hash: (string-ascii 64)
  }
)

;; Reader ratings
(define-map ratings
  { article-id: uint, rater: principal }
  {
    credibility-score: uint,
    rating-height: uint
  }
)

;; Staking records
(define-map stakes
  { article-id: uint, staker: principal }
  {
    amount: uint,
    stake-height: uint,
    claimed: bool
  }
)

;; User rewards tracking
(define-map pending-rewards principal uint)

;; Article verification tracking
(define-map article-verifiers
  { article-id: uint }
  { verifier-count: uint }
)

;; Read-Only Functions

(define-read-only (get-user-profile (user principal))
  (map-get? users user)
)

(define-read-only (get-article-details (article-id uint))
  (map-get? articles article-id)
)

(define-read-only (get-verification-details (article-id uint) (verifier principal))
  (map-get? verifications { article-id: article-id, verifier: verifier })
)

(define-read-only (get-user-rating (article-id uint) (rater principal))
  (map-get? ratings { article-id: article-id, rater: rater })
)

(define-read-only (get-stake-details (article-id uint) (staker principal))
  (map-get? stakes { article-id: article-id, staker: staker })
)

(define-read-only (get-pending-rewards (user principal))
  (default-to u0 (map-get? pending-rewards user))
)

(define-read-only (get-article-count)
  (var-get article-counter)
)

(define-read-only (is-fact-checker (user principal))
  (default-to false (map-get? authorized-fact-checkers user))
)

(define-read-only (get-user-reputation (user principal))
  (match (map-get? users user)
    user-data (ok (get reputation user-data))
    (err err-not-registered)
  )
)

(define-read-only (get-integrity-rating (article-id uint))
  (match (map-get? articles article-id)
    article-data
      (if (> (get verification-count article-data) u0)
        (ok (/ (get total-integrity-score article-data) (get verification-count article-data)))
        (ok u0)
      )
    (err err-article-not-found)
  )
)

(define-read-only (get-verification-count (article-id uint))
  (match (map-get? articles article-id)
    article-data (ok (get verification-count article-data))
    (err err-article-not-found)
  )
)

(define-read-only (get-user-role (user principal))
  (match (map-get? users user)
    user-data (ok (get role user-data))
    (err err-not-registered)
  )
)

;; Public Functions

(define-public (register-user (user-role uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (or (is-eq user-role role-journalist) 
                  (is-eq user-role role-reader))
              (err err-invalid-role))
    (asserts! (is-none (map-get? users caller)) (err err-already-registered))
    (ok (map-set users caller
      {
        role: user-role,
        reputation: u100,
        articles-submitted: u0,
        verifications-completed: u0,
        ratings-given: u0,
        total-earned: u0,
        registration-height: stacks-block-height
      }
    ))
  )
)

(define-public (submit-article 
    (title (string-ascii 256))
    (content-hash (string-ascii 64))
    (category (string-ascii 64))
  )
  (let
    (
      (caller tx-sender)
      (article-id (+ (var-get article-counter) u1))
      (user-data (unwrap! (map-get? users caller) (err err-not-registered)))
    )
    (asserts! (is-eq (get role user-data) role-journalist) (err err-not-authorized))
    (var-set article-counter article-id)
    (map-set articles article-id
      {
        author: caller,
        title: title,
        content-hash: content-hash,
        category: category,
        submission-height: stacks-block-height,
        verification-count: u0,
        total-integrity-score: u0,
        total-stakes: u0,
        reward-pool: u0,
        verified: false
      }
    )
    (map-set users caller
      (merge user-data { articles-submitted: (+ (get articles-submitted user-data) u1) })
    )
    (ok article-id)
  )
)

(define-public (verify-article 
    (article-id uint)
    (integrity-score uint)
    (comments-hash (string-ascii 64))
  )
  (let
    (
      (caller tx-sender)
      (article-data (unwrap! (map-get? articles article-id) (err err-article-not-found)))
      (verifier-data (unwrap! (map-get? users caller) (err err-not-registered)))
    )
    (asserts! (default-to false (map-get? authorized-fact-checkers caller)) (err err-not-authorized))
    (asserts! (>= integrity-score u0) (err err-invalid-rating))
    (asserts! (<= integrity-score u100) (err err-invalid-rating))
    (asserts! (is-none (map-get? verifications { article-id: article-id, verifier: caller }))
              (err err-already-verified))
    
    (map-set verifications
      { article-id: article-id, verifier: caller }
      {
        integrity-score: integrity-score,
        verification-height: stacks-block-height,
        comments-hash: comments-hash
      }
    )
    
    (let
      (
        (new-verification-count (+ (get verification-count article-data) u1))
        (new-total-score (+ (get total-integrity-score article-data) integrity-score))
        (is-verified (>= new-verification-count u3))
      )
      (map-set articles article-id
        (merge article-data
          {
            verification-count: new-verification-count,
            total-integrity-score: new-total-score,
            verified: is-verified
          }
        )
      )
      
      (map-set users caller
        (merge verifier-data 
          { 
            verifications-completed: (+ (get verifications-completed verifier-data) u1),
            reputation: (+ (get reputation verifier-data) u5)
          }
        )
      )
      
      (unwrap! (add-user-reward caller verification-reward) (err err-reward-failed))
      
      (if is-verified
        (unwrap! (distribute-article-reward article-id) (err err-reward-failed))
        true
      )
      (ok true)
    )
  )
)

(define-public (rate-article (article-id uint) (credibility-score uint))
  (let
    (
      (caller tx-sender)
      (article-data (unwrap! (map-get? articles article-id) (err err-article-not-found)))
      (rater-data (unwrap! (map-get? users caller) (err err-not-registered)))
    )
    (asserts! (>= credibility-score u0) (err err-invalid-rating))
    (asserts! (<= credibility-score u10) (err err-invalid-rating))
    (asserts! (get verified article-data) (err err-not-authorized))
    
    (map-set ratings
      { article-id: article-id, rater: caller }
      {
        credibility-score: credibility-score,
        rating-height: stacks-block-height
      }
    )
    
    (map-set users caller
      (merge rater-data
        { 
          ratings-given: (+ (get ratings-given rater-data) u1),
          reputation: (+ (get reputation rater-data) u1)
        }
      )
    )
    
    (unwrap! (add-user-reward caller rating-reward) (err err-reward-failed))
    (ok true)
  )
)

(define-public (stake-on-article (article-id uint) (amount uint))
  (let
    (
      (caller tx-sender)
      (article-data (unwrap! (map-get? articles article-id) (err err-article-not-found)))
      (staker-data (unwrap! (map-get? users caller) (err err-not-registered)))
    )
    (asserts! (> amount u0) (err err-insufficient-balance))
    (asserts! (is-none (map-get? stakes { article-id: article-id, staker: caller }))
              (err err-already-staked))
    
    (map-set stakes
      { article-id: article-id, staker: caller }
      {
        amount: amount,
        stake-height: stacks-block-height,
        claimed: false
      }
    )
    
    (map-set articles article-id
      (merge article-data
        {
          total-stakes: (+ (get total-stakes article-data) amount),
          reward-pool: (+ (get reward-pool article-data) (/ amount u10))
        }
      )
    )
    (ok true)
  )
)

(define-public (claim-rewards)
  (let
    (
      (caller tx-sender)
      (reward-amount (get-pending-rewards caller))
    )
    (asserts! (> reward-amount u0) (err err-no-rewards))
    (map-delete pending-rewards caller)
    (let
      (
        (user-data (unwrap! (map-get? users caller) (err err-not-registered)))
      )
      (map-set users caller
        (merge user-data
          { total-earned: (+ (get total-earned user-data) reward-amount) }
        )
      )
    )
    (ok reward-amount)
  )
)

(define-public (authorize-fact-checker (checker principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (let
      (
        (user-data (unwrap! (map-get? users checker) (err err-not-registered)))
      )
      (map-set users checker
        (merge user-data { role: role-fact-checker })
      )
    )
    (ok (map-set authorized-fact-checkers checker true))
  )
)

(define-public (revoke-fact-checker (checker principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (ok (map-delete authorized-fact-checkers checker))
  )
)

;; Private Functions

(define-private (add-user-reward (user principal) (amount uint))
  (ok (map-set pending-rewards user (+ (get-pending-rewards user) amount)))
)

(define-private (distribute-article-reward (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) (err err-article-not-found)))
      (author (get author article-data))
      (author-data (unwrap! (map-get? users author) (err err-not-registered)))
      (reputation-bonus (* (get reputation author-data) reputation-multiplier))
      (total-reward (+ base-article-reward reputation-bonus))
    )
    (unwrap! (add-user-reward author total-reward) (err err-reward-failed))
    (map-set users author
      (merge author-data
        { reputation: (+ (get reputation author-data) u10) }
      )
    )
    (ok true)
  )
)

(define-private (calculate-weighted-rating (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) (err err-article-not-found)))
    )
    (if (> (get verification-count article-data) u0)
      (ok (/ (get total-integrity-score article-data) (get verification-count article-data)))
      (ok u0)
    )
  )
)

