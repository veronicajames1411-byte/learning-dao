;; Learning DAO - Crypto-Powered Online Learning Platform
;; A decentralized platform where course creators earn tokens based on learner engagement

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-course-full (err u106))
(define-constant err-already-enrolled (err u107))
(define-constant err-course-inactive (err u108))
(define-constant err-invalid-engagement (err u109))
(define-constant err-withdrawal-failed (err u110))

;; Data Variables
(define-data-var platform-fee-percentage uint u5) ;; 5% default platform fee
(define-data-var total-courses uint u0)
(define-data-var total-enrollments uint u0)
(define-data-var platform-treasury uint u0)
(define-data-var minimum-course-price uint u1000000) ;; 1 STX minimum
(define-data-var maximum-engagement-score uint u100)

;; Data Maps

;; Course structure storing all course details
(define-map courses
  { course-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    price: uint,
    max-students: uint,
    current-students: uint,
    total-engagement-score: uint,
    total-rewards-earned: uint,
    is-active: bool,
    created-at: uint,
    duration-blocks: uint,
    category: (string-ascii 50)
  }
)

;; Student enrollment tracking
(define-map enrollments
  { course-id: uint, student: principal }
  {
    enrolled-at: uint,
    engagement-score: uint,
    completion-percentage: uint,
    participation-count: uint,
    last-activity: uint,
    has-completed: bool,
    feedback-rating: uint
  }
)

;; Creator statistics and balances
(define-map creator-stats
  { creator: principal }
  {
    total-courses: uint,
    total-students: uint,
    total-earnings: uint,
    average-rating: uint,
    pending-rewards: uint
  }
)

;; Student learning history
(define-map student-stats
  { student: principal }
  {
    total-enrollments: uint,
    completed-courses: uint,
    total-spent: uint,
    average-engagement: uint
  }
)

;; Course categories for organization
(define-map course-categories
  { category: (string-ascii 50) }
  { course-count: uint }
)

;; Creator pending withdrawals
(define-map pending-withdrawals
  { creator: principal }
  { amount: uint }
)

;; Read-only functions

(define-read-only (get-course (course-id uint))
  (map-get? courses { course-id: course-id })
)

(define-read-only (get-enrollment (course-id uint) (student principal))
  (map-get? enrollments { course-id: course-id, student: student })
)

(define-read-only (get-creator-stats (creator principal))
  (map-get? creator-stats { creator: creator })
)

(define-read-only (get-student-stats (student principal))
  (map-get? student-stats { student: student })
)

(define-read-only (get-platform-fee)
  (var-get platform-fee-percentage)
)

(define-read-only (get-total-courses)
  (var-get total-courses)
)

(define-read-only (get-total-enrollments)
  (var-get total-enrollments)
)

(define-read-only (get-platform-treasury)
  (var-get platform-treasury)
)

(define-read-only (calculate-creator-reward (course-price uint) (engagement-score uint))
  (let
    (
      (platform-fee (/ (* course-price (var-get platform-fee-percentage)) u100))
      (base-reward (- course-price platform-fee))
      (engagement-multiplier (/ (* engagement-score u100) (var-get maximum-engagement-score)))
      (final-reward (/ (* base-reward engagement-multiplier) u100))
    )
    final-reward
  )
)

(define-read-only (get-course-capacity-available (course-id uint))
  (match (map-get? courses { course-id: course-id })
    course-data
      (ok (- (get max-students course-data) (get current-students course-data)))
    err-not-found
  )
)

;; Private functions

(define-private (update-creator-stats-on-course-creation (creator principal))
  (let
    (
      (current-stats (default-to
        { total-courses: u0, total-students: u0, total-earnings: u0, average-rating: u0, pending-rewards: u0 }
        (map-get? creator-stats { creator: creator })
      ))
    )
    (map-set creator-stats
      { creator: creator }
      (merge current-stats { total-courses: (+ (get total-courses current-stats) u1) })
    )
  )
)

(define-private (update-student-stats-on-enrollment (student principal) (course-price uint))
  (let
    (
      (current-stats (default-to
        { total-enrollments: u0, completed-courses: u0, total-spent: u0, average-engagement: u0 }
        (map-get? student-stats { student: student })
      ))
    )
    (map-set student-stats
      { student: student }
      (merge current-stats
        {
          total-enrollments: (+ (get total-enrollments current-stats) u1),
          total-spent: (+ (get total-spent current-stats) course-price)
        }
      )
    )
  )
)

;; Public functions

;; Create a new course
(define-public (create-course
    (title (string-ascii 100))
    (description (string-ascii 500))
    (price uint)
    (max-students uint)
    (duration-blocks uint)
    (category (string-ascii 50))
  )
  (let
    (
      (course-id (+ (var-get total-courses) u1))
    )
    (asserts! (>= price (var-get minimum-course-price)) err-invalid-input)
    (asserts! (> max-students u0) err-invalid-input)
    (asserts! (> duration-blocks u0) err-invalid-input)
    
    (map-set courses
      { course-id: course-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        price: price,
        max-students: max-students,
        current-students: u0,
        total-engagement-score: u0,
        total-rewards-earned: u0,
        is-active: true,
        created-at: burn-block-height,
        duration-blocks: duration-blocks,
        category: category
      }
    )
    
    (update-creator-stats-on-course-creation tx-sender)
    (var-set total-courses course-id)
    
    (ok course-id)
  )
)

;; Enroll a student in a course
(define-public (enroll-in-course (course-id uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
      (course-price (get price course-data))
    )
    (asserts! (get is-active course-data) err-course-inactive)
    (asserts! (< (get current-students course-data) (get max-students course-data)) err-course-full)
    (asserts! (is-none (map-get? enrollments { course-id: course-id, student: tx-sender })) err-already-enrolled)
    
    ;; Process payment
    (try! (stx-transfer? course-price tx-sender (as-contract tx-sender)))
    
    ;; Create enrollment record
    (map-set enrollments
      { course-id: course-id, student: tx-sender }
      {
        enrolled-at: burn-block-height,
        engagement-score: u0,
        completion-percentage: u0,
        participation-count: u0,
        last-activity: burn-block-height,
        has-completed: false,
        feedback-rating: u0
      }
    )
    
    ;; Update course student count
    (map-set courses
      { course-id: course-id }
      (merge course-data { current-students: (+ (get current-students course-data) u1) })
    )
    
    ;; Update student stats
    (update-student-stats-on-enrollment tx-sender course-price)
    (var-set total-enrollments (+ (var-get total-enrollments) u1))
    
    (ok true)
  )
)

;; Record student engagement
(define-public (record-engagement (course-id uint) (student principal) (engagement-score uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
      (enrollment-data (unwrap! (map-get? enrollments { course-id: course-id, student: student }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator course-data)) err-unauthorized)
    (asserts! (<= engagement-score (var-get maximum-engagement-score)) err-invalid-engagement)
    
    ;; Update enrollment engagement
    (map-set enrollments
      { course-id: course-id, student: student }
      (merge enrollment-data
        {
          engagement-score: engagement-score,
          participation-count: (+ (get participation-count enrollment-data) u1),
          last-activity: burn-block-height
        }
      )
    )
    
    ;; Update course total engagement
    (map-set courses
      { course-id: course-id }
      (merge course-data
        { total-engagement-score: (+ (get total-engagement-score course-data) engagement-score) }
      )
    )
    
    (ok true)
  )
)

;; Update course completion status
(define-public (mark-course-complete (course-id uint) (completion-percentage uint))
  (let
    (
      (enrollment-data (unwrap! (map-get? enrollments { course-id: course-id, student: tx-sender }) err-not-found))
    )
    (asserts! (<= completion-percentage u100) err-invalid-input)
    
    (map-set enrollments
      { course-id: course-id, student: tx-sender }
      (merge enrollment-data
        {
          completion-percentage: completion-percentage,
          has-completed: (>= completion-percentage u100),
          last-activity: burn-block-height
        }
      )
    )
    
    ;; Update student stats if fully completed
    (if (>= completion-percentage u100)
      (let
        (
          (student-data (default-to
            { total-enrollments: u0, completed-courses: u0, total-spent: u0, average-engagement: u0 }
            (map-get? student-stats { student: tx-sender })
          ))
        )
        (map-set student-stats
          { student: tx-sender }
          (merge student-data { completed-courses: (+ (get completed-courses student-data) u1) })
        )
      )
      true
    )
    
    (ok true)
  )
)

;; Submit course feedback
(define-public (submit-feedback (course-id uint) (rating uint))
  (let
    (
      (enrollment-data (unwrap! (map-get? enrollments { course-id: course-id, student: tx-sender }) err-not-found))
    )
    (asserts! (<= rating u5) err-invalid-input) ;; Rating from 1-5
    (asserts! (>= rating u1) err-invalid-input)
    
    (map-set enrollments
      { course-id: course-id, student: tx-sender }
      (merge enrollment-data { feedback-rating: rating })
    )
    
    (ok true)
  )
)

;; Calculate and distribute rewards to course creator
(define-public (claim-creator-rewards (course-id uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
      (creator (get creator course-data))
      (total-revenue (* (get price course-data) (get current-students course-data)))
      (platform-fee (/ (* total-revenue (var-get platform-fee-percentage)) u100))
      (creator-share (- total-revenue platform-fee))
    )
    (asserts! (is-eq tx-sender creator) err-unauthorized)
    (asserts! (> creator-share u0) err-insufficient-funds)
    
    ;; Transfer rewards to creator
    (try! (as-contract (stx-transfer? creator-share tx-sender creator)))
    
    ;; Update platform treasury
    (var-set platform-treasury (+ (var-get platform-treasury) platform-fee))
    
    ;; Update course rewards
    (map-set courses
      { course-id: course-id }
      (merge course-data { total-rewards-earned: (+ (get total-rewards-earned course-data) creator-share) })
    )
    
    ;; Update creator stats
    (let
      (
        (creator-data (default-to
          { total-courses: u0, total-students: u0, total-earnings: u0, average-rating: u0, pending-rewards: u0 }
          (map-get? creator-stats { creator: creator })
        ))
      )
      (map-set creator-stats
        { creator: creator }
        (merge creator-data { total-earnings: (+ (get total-earnings creator-data) creator-share) })
      )
    )
    
    (ok creator-share)
  )
)

;; Deactivate a course
(define-public (deactivate-course (course-id uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator course-data)) err-unauthorized)
    
    (map-set courses
      { course-id: course-id }
      (merge course-data { is-active: false })
    )
    
    (ok true)
  )
)

;; Reactivate a course
(define-public (reactivate-course (course-id uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator course-data)) err-unauthorized)
    
    (map-set courses
      { course-id: course-id }
      (merge course-data { is-active: true })
    )
    
    (ok true)
  )
)

;; Administrative functions

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u20) err-invalid-input) ;; Max 20% fee
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (set-minimum-course-price (new-price uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set minimum-course-price new-price)
    (ok true)
  )
)

(define-public (withdraw-platform-treasury (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get platform-treasury)) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set platform-treasury (- (var-get platform-treasury) amount))
    
    (ok true)
  )
)

(define-public (emergency-pause-course (course-id uint))
  (let
    (
      (course-data (unwrap! (map-get? courses { course-id: course-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set courses
      { course-id: course-id }
      (merge course-data { is-active: false })
    )
    
    (ok true)
  )
)

;; title: learning-platform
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

