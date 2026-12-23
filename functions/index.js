/**
 * 토스페이먼츠 결제 승인 + 수강 배정 Cloud Function (v1, Node 20)
 *
 * 문서용 테스트 시크릿 키(기본값): test_sk_zXLkKEypNArWmo50nX3lmeaxYG5R
 * 실제 상점 키로 반드시 교체하세요.
 *   firebase functions:config:set toss.secret="YOUR_SECRET_KEY"
 */
const functions = require("firebase-functions");
const admin = require("firebase-admin");
const https = require("https");
const { collectTalkTopics } = require("./talkFeeds");
const {
  memberTeacherPatch,
  shouldFillMemberTeacher,
} = require("./memberTeacher");
const crypto = require("crypto");

admin.initializeApp();

const DEFAULT_TEST_SECRET = "test_sk_zXLkKEypNArWmo50nX3lmeaxYG5R";
const DEADLINE_WEEKS_PER_SESSION = 2;
const LECTURE_PLAN = "lecture";
const SPEAKING_PLAN = "speaking";
const SPEAKING_COURSE_ID = "native_speaking";
const LECTURE_ACCESS_WEEKS = 24;
const MS_PER_DAY = 24 * 60 * 60 * 1000;

function toJsDate(value) {
  if (!value) return null;
  if (value instanceof Date) return value;
  if (typeof value.toDate === "function") return value.toDate();
  return null;
}

function startOfKstDay(date) {
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  return new Date(
    Date.UTC(kst.getUTCFullYear(), kst.getUTCMonth(), kst.getUTCDate()) -
      9 * 60 * 60 * 1000
  );
}

function addDays(date, days) {
  return new Date(date.getTime() + days * MS_PER_DAY);
}

function expiresAtFromStart(start, totalSessions) {
  const total = Math.max(0, Number(totalSessions) || 0);
  return addDays(startOfKstDay(start), total * DEADLINE_WEEKS_PER_SESSION * 7);
}

function enrollmentPlan(payment) {
  const courseId = payment && payment.courseId ? String(payment.courseId) : "";
  if (courseId === SPEAKING_COURSE_ID) return SPEAKING_PLAN;
  if (courseId.indexOf("junior_") === 0 || courseId === "enrolled_free_talk") {
    return SPEAKING_PLAN;
  }
  const plan = payment && payment.plan ? String(payment.plan) : "";
  if (plan === LECTURE_PLAN || plan === SPEAKING_PLAN) return plan;
  return "bundle";
}

function enrollmentExpiresAt(start, plan, totalSessions) {
  if (plan === LECTURE_PLAN) {
    return addDays(startOfKstDay(start), LECTURE_ACCESS_WEEKS * 7);
  }
  return expiresAtFromStart(start, totalSessions);
}

function extendedExpiresAt(currentExpires, addedSessions, now, addedWeeks) {
  const clock = startOfKstDay(now || new Date());
  const current = currentExpires ? startOfKstDay(currentExpires) : null;
  const base = current && current.getTime() > clock.getTime() ? current : clock;
  const weeks =
    addedWeeks != null
      ? Math.max(0, Number(addedWeeks) || 0)
      : Math.max(0, Number(addedSessions) || 0) * DEADLINE_WEEKS_PER_SESSION;
  return addDays(base, weeks * 7);
}

function isExtensionPayment(payment) {
  return payment && payment.purpose === "extension";
}

function isUpgradePayment(payment) {
  return payment && payment.purpose === "upgrade";
}

function remainingDeadlineWeeks(expiresAt, now) {
  const leftDays = Math.floor(
    (startOfKstDay(expiresAt).getTime() - startOfKstDay(now).getTime()) /
      MS_PER_DAY
  );
  if (leftDays < 0) return 0;
  return Math.floor((leftDays + 6) / 7);
}

function isoWeekKeyKst(date) {
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  const d = new Date(
    Date.UTC(kst.getUTCFullYear(), kst.getUTCMonth(), kst.getUTCDate())
  );
  const dayNum = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const weekNo = Math.ceil(((d - yearStart) / MS_PER_DAY + 1) / 7);
  return d.getUTCFullYear() + "-" + String(weekNo).padStart(2, "0");
}

function kstWeekRange(now) {
  const today = startOfKstDay(now);
  const kst = new Date(now.getTime() + 9 * 60 * 60 * 1000);
  const day = kst.getUTCDay();
  const mondayOffset = day === 0 ? -6 : 1 - day;
  const monday = addDays(today, mondayOffset);
  const sundayEnd = addDays(monday, 7);
  return { monday, sundayEnd };
}

function getTossSecret() {
  try {
    const cfg = functions.config();
    if (cfg.toss && cfg.toss.secret) return cfg.toss.secret;
  } catch (_) {}
  return process.env.TOSS_SECRET_KEY || DEFAULT_TEST_SECRET;
}

function tossConfirm({ secret, paymentKey, orderId, amount }) {
  const body = JSON.stringify({ paymentKey, orderId, amount });
  const authHeader =
    "Basic " + Buffer.from(secret + ":").toString("base64");

  return new Promise((resolve, reject) => {
    const req = https.request(
      {
        hostname: "api.tosspayments.com",
        path: "/v1/payments/confirm",
        method: "POST",
        headers: {
          Authorization: authHeader,
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(body),
        },
      },
      (res) => {
        let raw = "";
        res.on("data", (chunk) => (raw += chunk));
        res.on("end", () => {
          let json = {};
          try {
            json = JSON.parse(raw || "{}");
          } catch (_) {}
          resolve({ ok: res.statusCode >= 200 && res.statusCode < 300, status: res.statusCode, body: json });
        });
      }
    );
    req.on("error", reject);
    req.write(body);
    req.end();
  });
}

function occupiedDocId(teacherUid, dateKey, time) {
  return `${teacherUid}_${dateKey}_${String(time).replace(/:/g, "")}`;
}

async function confirmFixedSchedule(db, orderId) {
  const snap = await db
    .collection("week_bookings")
    .where("orderId", "==", orderId)
    .get();
  if (snap.empty) return;
  let batch = db.batch();
  let writes = 0;
  async function flush() {
    if (writes === 0) return;
    await batch.commit();
    batch = db.batch();
    writes = 0;
  }
  for (const doc of snap.docs) {
    const data = doc.data() || {};
    if (data.fixedSchedule !== true) continue;
    if (data.status !== "pending" && data.status !== "confirmed") continue;
    batch.update(doc.ref, {
      status: "confirmed",
      confirmedAt: admin.firestore.FieldValue.serverTimestamp(),
      confirmedBy: "결제",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    writes += 1;
    const teacherUid = String(data.teacherId || data.nativeTeacherUid || "");
    const dateKey = String(data.dateKey || "");
    const time = String(data.time || "");
    if (teacherUid && dateKey && time) {
      batch.set(
        db.collection("teacher_occupied_slots").doc(
          occupiedDocId(teacherUid, dateKey, time)
        ),
        { holdUntil: admin.firestore.FieldValue.delete() },
        { merge: true }
      );
      writes += 1;
    }
    if (writes >= 400) await flush();
  }
  await flush();
}

exports.sweepExpiredFixedHolds = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated",
        "로그인이 필요합니다."
      );
    }
    const teacherUid = String((data && data.teacherUid) || "");
    if (!teacherUid) return { ok: true, released: 0 };
    const db = admin.firestore();
    const nowMs = Date.now();
    const occSnap = await db
      .collection("teacher_occupied_slots")
      .where("teacherId", "==", teacherUid)
      .get();
    let released = 0;
    for (const doc of occSnap.docs) {
      const occ = doc.data() || {};
      const holdUntil = occ.holdUntil;
      if (!holdUntil || typeof holdUntil.toMillis !== "function") continue;
      if (holdUntil.toMillis() > nowMs) continue;
      const bookingId = String(occ.bookingId || "");
      if (!bookingId) {
        await doc.ref.delete();
        released += 1;
        continue;
      }
      const bookingRef = db.collection("week_bookings").doc(bookingId);
      const bookingSnap = await bookingRef.get();
      if (!bookingSnap.exists) {
        await doc.ref.delete();
        released += 1;
        continue;
      }
      const booking = bookingSnap.data() || {};
      if (booking.fixedSchedule !== true || booking.status !== "pending") {
        continue;
      }
      const orderId = String(booking.orderId || "");
      let paymentStatus = "pending";
      if (orderId) {
        const payment = await db.collection("payments").doc(orderId).get();
        paymentStatus = payment.exists
          ? String((payment.data() || {}).status || "")
          : "failed";
      }
      if (paymentStatus === "paid" || paymentStatus === "authorized") continue;
      await bookingRef.update({
        status: "cancelled",
        cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
        cancelledBy: "hold-expired",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await doc.ref.delete();
      released += 1;
    }
    return { ok: true, released };
  });

exports.confirmTossPayment = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated",
        "로그인이 필요합니다."
      );
    }

    const { paymentKey, orderId, amount } = data || {};
    if (!paymentKey || !orderId || amount == null) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "paymentKey, orderId, amount가 필요합니다."
      );
    }

    const amountNum = Number(amount);
    if (!Number.isFinite(amountNum) || amountNum <= 0) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "결제 금액이 올바르지 않습니다."
      );
    }

    const db = admin.firestore();
    const paymentRef = db.collection("payments").doc(orderId);
    const paymentSnap = await paymentRef.get();

    if (!paymentSnap.exists) {
      throw new functions.https.HttpsError(
        "not-found",
        "주문 정보를 찾을 수 없습니다."
      );
    }

    const payment = paymentSnap.data();
    if (payment.userId !== context.auth.uid) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "본인 주문만 승인할 수 있습니다."
      );
    }

    if (payment.status === "paid") {
      return {
        ok: true,
        message: "이미 결제 완료된 주문입니다.",
        alreadyPaid: true,
      };
    }

    if (Number(payment.amount) !== amountNum) {
      await paymentRef.update({
        status: "failed",
        failReason: "금액 불일치",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "결제 금액이 주문 금액과 일치하지 않습니다."
      );
    }

    const secret = getTossSecret();
    const tossRes = await tossConfirm({
      secret,
      paymentKey,
      orderId,
      amount: amountNum,
    });
    const tossBody = tossRes.body || {};

    if (!tossRes.ok) {
      await paymentRef.update({
        status: "failed",
        failReason: tossBody.message || tossBody.code || "승인 실패",
        paymentKey,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      throw new functions.https.HttpsError(
        "aborted",
        tossBody.message || "토스 결제 승인에 실패했습니다."
      );
    }

    const courseId = payment.courseId;
    const plan = enrollmentPlan(payment);
    const totalSessions =
      payment.totalSessions == null ? 8 : Number(payment.totalSessions);
    const userId = payment.userId;

    const existing = await db
      .collection("enrollments")
      .where("userId", "==", userId)
      .get();

    let enrollmentRef = null;
    for (const doc of existing.docs) {
      if (doc.data().courseId === courseId && doc.data().isActive !== false) {
        enrollmentRef = doc.ref;
        break;
      }
    }

    const teacherUid = payment.nativeTeacherUid || "";
    const enrollmentPayload = {
      userId,
      email: payment.email || "",
      memberName: payment.memberName || "",
      courseId,
      plan,
      isActive: true,
      totalSessions,
      isPaid: true,
      paidAmount: amountNum,
      paymentNote: "토스페이먼츠 자동결제",
      nativeTeacherId: payment.nativeTeacherId || "",
      nativeTeacherName: payment.nativeTeacherName || "",
      nativeTeacherUid: teacherUid,
      paidAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (teacherUid) enrollmentPayload.teacherId = teacherUid;
    const juniorLevel = Number(payment.juniorLevel);
    const juniorBand = String(payment.juniorLevelBand || "");
    if (
      String(courseId || "").indexOf("junior_") === 0 &&
      Number.isInteger(juniorLevel) &&
      juniorLevel >= 1 &&
      juniorLevel <= 6 &&
      (juniorBand === "elementary" || juniorBand === "middle")
    ) {
      enrollmentPayload.juniorLevel = juniorLevel;
      enrollmentPayload.juniorLevelBand = juniorBand;
    }

    if (enrollmentRef) {
      const prev = (await enrollmentRef.get()).data() || {};
      const completed = Number(prev.completedSessions || 0);
      let payload;
      if (isUpgradePayment(payment)) {
        const prevTotal = Number(prev.totalSessions || 0);
        const total =
          Number(totalSessions || 0) > prevTotal
            ? Number(totalSessions || 0)
            : prevTotal;
        const added = Math.max(0, total - prevTotal);
        payload = {
          ...enrollmentPayload,
          plan: "bundle",
          totalSessions: total,
          completedSessions: completed,
          remainingSessions: Math.max(0, total - completed),
          paidAmount: Number(prev.paidAmount || 0) + amountNum,
          paymentNote: "패키지 업그레이드 차액",
          expiresAt: admin.firestore.Timestamp.fromDate(
            extendedExpiresAt(toJsDate(prev.expiresAt), added, new Date())
          ),
        };
        if (!payment.nativeTeacherUid && prev.nativeTeacherUid) {
          payload.nativeTeacherId = prev.nativeTeacherId || "";
          payload.nativeTeacherName = prev.nativeTeacherName || "";
          payload.nativeTeacherUid = prev.nativeTeacherUid || "";
        }
      } else if (isExtensionPayment(payment) && plan === LECTURE_PLAN) {
        payload = {
          ...enrollmentPayload,
          plan: LECTURE_PLAN,
          totalSessions: Number(prev.totalSessions || 0),
          completedSessions: completed,
          remainingSessions: Math.max(
            0,
            Number(prev.totalSessions || 0) - completed
          ),
          paidAmount: Number(prev.paidAmount || 0) + amountNum,
          paymentNote: "수강 연장 결제",
          expiresAt: admin.firestore.Timestamp.fromDate(
            extendedExpiresAt(
              toJsDate(prev.expiresAt),
              0,
              new Date(),
              LECTURE_ACCESS_WEEKS
            )
          ),
        };
      } else if (isExtensionPayment(payment)) {
        const added = Number(totalSessions || 0);
        const prevTotal = Number(prev.totalSessions || 0);
        const total = prevTotal + added;
        payload = {
          ...enrollmentPayload,
          totalSessions: total,
          completedSessions: completed,
          remainingSessions: Math.max(0, total - completed),
          paidAmount: Number(prev.paidAmount || 0) + amountNum,
          paymentNote: "수강 연장 결제",
          expiresAt: admin.firestore.Timestamp.fromDate(
            extendedExpiresAt(toJsDate(prev.expiresAt), added, new Date())
          ),
        };
        if (!payment.nativeTeacherUid && prev.nativeTeacherUid) {
          payload.nativeTeacherId = prev.nativeTeacherId || "";
          payload.nativeTeacherName = prev.nativeTeacherName || "";
          payload.nativeTeacherUid = prev.nativeTeacherUid || "";
        }
      } else {
        payload = {
          ...enrollmentPayload,
          completedSessions: completed,
          remainingSessions: Math.max(0, totalSessions - completed),
        };
        if (!prev.expiresAt) {
          const start = toJsDate(prev.createdAt) || new Date();
          payload.expiresAt = admin.firestore.Timestamp.fromDate(
            enrollmentExpiresAt(start, plan, totalSessions)
          );
        }
      }
      await enrollmentRef.update(payload);
    } else {
      await db.collection("enrollments").add({
        ...enrollmentPayload,
        completedSessions: 0,
        remainingSessions: totalSessions,
        expiresAt: admin.firestore.Timestamp.fromDate(
          enrollmentExpiresAt(new Date(), plan, totalSessions)
        ),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    await paymentRef.update({
      status: "paid",
      paymentKey,
      method: tossBody.method || "CARD",
      tossResponse: {
        status: tossBody.status,
        approvedAt: tossBody.approvedAt || null,
        method: tossBody.method || null,
      },
      paidAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      awaitingServerConfirm: false,
    });

    const teacherPatch = memberTeacherPatch(payment);
    if (teacherPatch) {
      await db.collection("members").doc(userId).set(
        {
          ...teacherPatch,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }

    await confirmFixedSchedule(db, orderId);

    return {
      ok: true,
      message: isExtensionPayment(payment)
        ? "연장이 완료되었습니다. 내 강의실에서 이어서 들을 수 있습니다."
        : "결제가 완료되었고 수강이 배정되었습니다.",
    };
  });

const OWNER_EMAIL = "gienglish.paju@gmail.com";

async function staffRole(context) {
  if (!context.auth) return "";
  const email = String(
    (context.auth.token && context.auth.token.email) || ""
  )
    .trim()
    .toLowerCase();
  if (email === OWNER_EMAIL) return "owner";
  const snap = await admin
    .firestore()
    .collection("admins")
    .doc(context.auth.uid)
    .get();
  if (!snap.exists) return "";
  const data = snap.data() || {};
  if (data.isActive === false) return "";
  if (data.role === "owner") return "owner";
  if (data.role === "teacher") return "teacher";
  return "";
}

/// 수강 문서에만 강사 uid가 있고 회원 teacherId가 비어 있으면 채운다.
/// 이미 수동 배정된 teacherId는 유지한다.
async function syncMemberTeacherIfUnassigned(db, source) {
  const userId = String((source && source.userId) || "").trim();
  if (!userId) return false;
  const ref = db.collection("members").doc(userId);
  const snap = await ref.get();
  if (!snap.exists) return false;
  if (!shouldFillMemberTeacher(snap.data() || {}, source)) return false;
  const patch = memberTeacherPatch(source);
  await ref.set(
    {
      ...patch,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
  return true;
}

exports.syncCardPaidStudentOnEnrollment = functions
  .region("asia-northeast3")
  .firestore.document("enrollments/{enrollmentId}")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    try {
      await syncMemberTeacherIfUnassigned(
        admin.firestore(),
        change.after.data() || {}
      );
    } catch (err) {
      console.error("수강 강사 배정 동기화 실패", change.after.id, err);
    }
    return null;
  });

/// 이미 카드 결제한 수강생을 강사 화면 목록에 붙인다.
/// 강사는 본인, 메인 관리자는 지정 강사 또는 전체.
exports.syncCardPaidStudents = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated",
        "로그인이 필요합니다."
      );
    }
    const role = await staffRole(context);
    if (!role) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "강사 또는 메인 관리자만 수강생 배정을 맞출 수 있습니다."
      );
    }
    const requested = String((data && data.teacherUid) || "").trim();
    if (role === "teacher" && requested && requested !== context.auth.uid) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "본인 수강생만 맞출 수 있습니다."
      );
    }
    const db = admin.firestore();
    let query = db.collection("enrollments");
    const teacherUid = role === "teacher" ? context.auth.uid : requested;
    if (teacherUid) {
      query = query.where("nativeTeacherUid", "==", teacherUid);
    }
    const snap = await query.get();
    let updated = 0;
    for (const doc of snap.docs) {
      const filled = await syncMemberTeacherIfUnassigned(db, doc.data() || {});
      if (filled) updated += 1;
    }
    return { ok: true, updated };
  });

/// 이미 확정된 주니어·재원생 시간을 수강 문서에 옮겨, 운영자 화면에서 회차 날짜가 보이게 한다.
exports.publishFixedSessionPlans = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    const role = await staffRole(context);
    if (!role) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "강사 또는 메인 관리자만 수업 일정을 맞출 수 있습니다."
      );
    }
    const requested = String((data && data.teacherUid) || "").trim();
    if (role === "teacher" && requested && requested !== context.auth.uid) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "본인 수업만 맞출 수 있습니다."
      );
    }
    const db = admin.firestore();
    const teacherUid = role === "teacher" ? context.auth.uid : requested;
    const byId = new Map();
    async function addEnrollmentQuery(query) {
      const snap = await query.get();
      snap.docs.forEach((doc) => byId.set(doc.id, doc));
    }
    if (!teacherUid) {
      await addEnrollmentQuery(db.collection("enrollments"));
    } else {
      await addEnrollmentQuery(
        db.collection("enrollments").where("teacherId", "==", teacherUid)
      );
      await addEnrollmentQuery(
        db.collection("enrollments").where("nativeTeacherUid", "==", teacherUid)
      );
    }

    let batch = db.batch();
    let writes = 0;
    async function flush() {
      if (writes === 0) return;
      await batch.commit();
      batch = db.batch();
      writes = 0;
    }

    for (const doc of byId.values()) {
      const enrollment = doc.data() || {};
      const courseId = String(enrollment.courseId || "");
      const userId = String(enrollment.userId || "");
      if (!userId || !courseId) continue;
      if (courseId.indexOf("junior_") !== 0 && courseId !== "enrolled_free_talk") {
        continue;
      }
      const bookings = await db
        .collection("week_bookings")
        .where("userId", "==", userId)
        .where("courseId", "==", courseId)
        .get();
      const plan = [];
      const rosterTeacherId = String(enrollment.teacherId || teacherUid || "");
      let classTeacherUid = String(enrollment.nativeTeacherUid || "");
      let classTeacherName = String(enrollment.nativeTeacherName || "");
      let classTeacherId = String(enrollment.nativeTeacherId || "");
      bookings.docs.forEach((booking) => {
        const item = booking.data() || {};
        if (item.fixedSchedule !== true) return;
        if (item.status === "cancelled" || item.status === "rejected") return;
        const weekNumber = Number(item.weekNumber || 0);
        if (!weekNumber || !item.date || !item.time) return;
        plan.push({
          weekNumber,
          date: item.date,
          time: String(item.time),
        });
        if (!classTeacherUid) {
          classTeacherUid = String(item.teacherId || item.nativeTeacherUid || "");
          classTeacherName = String(item.nativeTeacherName || "");
          classTeacherId = String(item.nativeTeacherId || "");
        }
        if (rosterTeacherId && item.rosterTeacherId !== rosterTeacherId) {
          batch.update(booking.ref, { rosterTeacherId });
          writes += 1;
        }
      });
      plan.sort((a, b) => a.weekNumber - b.weekNumber);
      if (plan.length === 0) continue;
      const patch = {
        sessionPlan: plan,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (classTeacherUid) {
        patch.nativeTeacherUid = classTeacherUid;
        if (classTeacherName) patch.nativeTeacherName = classTeacherName;
        if (classTeacherId) patch.nativeTeacherId = classTeacherId;
      }
      batch.update(doc.ref, patch);
      writes += 1;
      if (writes >= 400) await flush();
    }
    await flush();
    return { ok: true };
  });

async function assertOwner(context, deniedMessage) {
  if (!context.auth) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "로그인이 필요합니다."
    );
  }
  const email = String(
    (context.auth.token && context.auth.token.email) || ""
  ).toLowerCase();
  if (email === "gienglish.paju@gmail.com") return;

  const snap = await admin
    .firestore()
    .collection("admins")
    .doc(context.auth.uid)
    .get();
  if (!snap.exists) {
    throw new functions.https.HttpsError("permission-denied", "권한이 없습니다.");
  }
  const data = snap.data() || {};
  if (data.isActive === false) {
    throw new functions.https.HttpsError("permission-denied", "권한이 없습니다.");
  }
  if (data.role !== "owner") {
    throw new functions.https.HttpsError(
      "permission-denied",
      deniedMessage || "메인 관리자만 할 수 있습니다."
    );
  }
}

function authErrorCode(err) {
  return (err && (err.code || (err.errorInfo && err.errorInfo.code))) || "";
}

/// 기존 강사에게 로그인 비밀번호를 만들거나 바꾼다.
/// Auth 계정이 없으면 강사 문서 id와 같은 uid로 계정을 다시 만든다.
exports.setTeacherPassword = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    await assertOwner(
      context,
      "메인 관리자만 강사 비밀번호를 설정할 수 있습니다."
    );

    const teacherUid = (data && data.teacherUid ? String(data.teacherUid) : "").trim();
    const password = data && data.password ? String(data.password) : "";
    if (!teacherUid) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "강사 정보가 없습니다."
      );
    }
    if (password.length < 6) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "비밀번호는 6자 이상으로 설정해주세요."
      );
    }
    if (teacherUid === context.auth.uid) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "메인 관리자 비밀번호는 여기서 바꾸지 않습니다."
      );
    }

    const db = admin.firestore();
    const adminRef = db.collection("admins").doc(teacherUid);
    const adminSnap = await adminRef.get();
    if (!adminSnap.exists) {
      throw new functions.https.HttpsError(
        "not-found",
        "강사 계정을 찾을 수 없습니다."
      );
    }
    const teacher = adminSnap.data() || {};
    if (teacher.role !== "teacher") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "서브 강사만 비밀번호를 설정할 수 있습니다."
      );
    }
    const email = String(teacher.email || "").trim();
    const name = String(teacher.name || "").trim();
    if (!email || !email.includes("@")) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "강사 이메일이 없습니다."
      );
    }

    const payload = {
      email,
      password,
      displayName: name || email,
      emailVerified: true,
      disabled: teacher.isActive === false,
    };

    try {
      await admin.auth().getUser(teacherUid);
      await admin.auth().updateUser(teacherUid, payload);
    } catch (err) {
      const code = authErrorCode(err);
      if (code !== "auth/user-not-found") {
        throw new functions.https.HttpsError(
          "internal",
          "비밀번호 설정에 실패했습니다."
        );
      }
      try {
        await admin.auth().createUser({ uid: teacherUid, ...payload });
      } catch (createErr) {
        const createCode = authErrorCode(createErr);
        if (createCode !== "auth/email-already-exists") {
          console.error("createUser 실패", createErr);
          throw new functions.https.HttpsError(
            "internal",
            "로그인 계정을 만들지 못했습니다."
          );
        }
        const existing = await admin.auth().getUserByEmail(email);
        if (existing.uid === teacherUid) {
          await admin.auth().updateUser(teacherUid, payload);
        } else {
          const otherAdmin = await db.collection("admins").doc(existing.uid).get();
          if (otherAdmin.exists) {
            throw new functions.https.HttpsError(
              "already-exists",
              "이 이메일은 다른 계정에 이미 사용 중입니다."
            );
          }
          await admin.auth().deleteUser(existing.uid);
          await admin.auth().createUser({ uid: teacherUid, ...payload });
        }
      }
    }

    await adminRef.set(
      {
        hasLoginPassword: true,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    return { ok: true };
  });

/// 서브 강사 활성/비활성. Firestore와 Auth 계정 정지를 함께 바꾼다.
/// 비활성화하면 결제 선택과 코티칭을 바로 끈다. 확정된 수업은 건드리지 않는다.
exports.setTeacherActive = functions
  .region("asia-northeast3")
  .https.onCall(async (data, context) => {
    await assertOwner(context, "메인 관리자만 강사 계정을 바꿀 수 있습니다.");

    const teacherUid = (data && data.teacherUid ? String(data.teacherUid) : "").trim();
    const isActive = !!(data && data.isActive);
    if (!teacherUid) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "강사 정보가 없습니다."
      );
    }
    if (teacherUid === context.auth.uid) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "메인 관리자는 비활성화할 수 없습니다."
      );
    }

    const db = admin.firestore();
    const adminRef = db.collection("admins").doc(teacherUid);
    const adminSnap = await adminRef.get();
    if (!adminSnap.exists) {
      throw new functions.https.HttpsError(
        "not-found",
        "강사 계정을 찾을 수 없습니다."
      );
    }
    const teacher = adminSnap.data() || {};
    if (teacher.role !== "teacher") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "메인 관리자는 비활성화할 수 없습니다."
      );
    }

    try {
      await admin.auth().updateUser(teacherUid, { disabled: !isActive });
      if (!isActive) {
        await admin.auth().revokeRefreshTokens(teacherUid);
      }
    } catch (err) {
      const code = authErrorCode(err);
      if (code !== "auth/user-not-found") {
        console.error("강사 Auth 상태 변경 실패", err);
        throw new functions.https.HttpsError(
          "internal",
          "로그인 계정 상태를 바꾸지 못했습니다."
        );
      }
    }

    const patch = {
      isActive,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (!isActive) {
      patch.bookingOffer = "off";
      patch.selectableAtCheckout = false;
      patch.acceptsCoTeaching = false;
    }
    await adminRef.set(patch, { merge: true });

    const profileId = publicTeacherProfileId(teacherUid, teacher);
    const profilePatch = {
      teacherUid,
      name: String(teacher.name || ""),
      isActive,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (!isActive) {
      profilePatch.bookingOffer = "off";
      profilePatch.selectableAtCheckout = false;
      profilePatch.acceptsCoTeaching = false;
    }
    await db.collection("native_teacher_accounts").doc(profileId).set(
      profilePatch,
      { merge: true }
    );

    return { ok: true, isActive };
  });

function publicTeacherProfileId(teacherUid, data) {
  const existing = String((data && data.nativeProfileId) || "");
  if (existing && existing.indexOf("native_temp_") !== 0) return existing;
  const email = String((data && data.email) || "").trim().toLowerCase();
  if (data && (data.role === "owner" || email === OWNER_EMAIL)) {
    return "native_owner_gi";
  }
  return "native_" + teacherUid;
}

function resolveBookingOffer(data, isOwner) {
  const raw = String((data && data.bookingOffer) || "");
  if (raw === "both" || raw === "coteach" || raw === "off") return raw;
  if (data && (Object.prototype.hasOwnProperty.call(data, "selectableAtCheckout") ||
      Object.prototype.hasOwnProperty.call(data, "acceptsCoTeaching"))) {
    const checkout = data.selectableAtCheckout !== false;
    const coteach = data.acceptsCoTeaching !== false;
    if (!checkout && !coteach) return "off";
    if (!checkout) return "coteach";
    return "both";
  }
  return isOwner ? "coteach" : "both";
}

/// 수강생 강사 선택 화면용. admins는 수강생이 직접 읽지 못하므로 서버에서 공개 프로필만 내려준다.
exports.listSelectableTeachers = functions
  .region("asia-northeast3")
  .https.onCall(async () => {
    const db = admin.firestore();
    const snap = await db.collection("admins").get();
    const teachers = [];

    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (data.isActive === false) continue;
      const name = String(data.name || "").trim();
      if (!name) continue;
      const id = publicTeacherProfileId(doc.id, data);
      const isOwner = data.role === "owner";
      const bookingOffer = resolveBookingOffer(data, isOwner);
      teachers.push({
        id,
        name,
        nationality: String(data.nationality || ""),
        intro: String(data.intro || ""),
        photoUrl: String(data.photoUrl || ""),
        accountUid: doc.id,
        isOwner,
        bookingOffer,
        selectableAtCheckout: bookingOffer === "both",
        acceptsCoTeaching: bookingOffer === "both" || bookingOffer === "coteach",
      });
    }

    teachers.sort((a, b) => {
      if (a.isOwner && !b.isOwner) return -1;
      if (!a.isOwner && b.isOwner) return 1;
      return String(a.name).localeCompare(String(b.name));
    });

    return { teachers };
  });

/** 승인된 알림톡 템플릿만 연결. 나머지는 기존 문자(SMS) 경로를 쓴다. */
const ALIMTALK_TEMPLATE_KEYS = {
  booking_confirmed: "tpl_booking_confirmed",
  booking_rejected: "tpl_booking_rejected",
  lesson_reminder: "tpl_lesson_reminder",
};

function readFunctionsConfig() {
  try {
    return functions.config() || {};
  } catch (_) {
    return {};
  }
}

function getSmsConfig() {
  const cfg = readFunctionsConfig();
  const sms = cfg.sms || {};
  if (sms.key && sms.secret && sms.from) {
    return {
      apiKey: String(sms.key),
      apiSecret: String(sms.secret),
      from: String(sms.from).replace(/[^0-9]/g, ""),
    };
  }
  const apiKey = process.env.SOLAPI_API_KEY || "";
  const apiSecret = process.env.SOLAPI_API_SECRET || "";
  const from = (process.env.SOLAPI_FROM || "").replace(/[^0-9]/g, "");
  if (apiKey && apiSecret && from) {
    return { apiKey, apiSecret, from };
  }
  return null;
}

function getAlimtalkConfig() {
  const cfg = readFunctionsConfig();
  const sms = cfg.sms || {};
  const kakao = cfg.kakao || {};
  const apiKey = String(sms.key || process.env.SOLAPI_API_KEY || "");
  const apiSecret = String(sms.secret || process.env.SOLAPI_API_SECRET || "");
  const pfId = String(kakao.pfid || process.env.SOLAPI_PF_ID || "").trim();
  if (!apiKey || !apiSecret || !pfId) return null;

  const templates = {};
  for (const [name, configKey] of Object.entries(ALIMTALK_TEMPLATE_KEYS)) {
    const envName = `SOLAPI_${configKey.toUpperCase()}`;
    const value = String(kakao[configKey] || process.env[envName] || "").trim();
    if (value) templates[name] = value;
  }
  return { apiKey, apiSecret, pfId, templates };
}

function normalizePhone(raw) {
  let value = String(raw || "").replace(/[^0-9]/g, "");
  if (value.startsWith("82") && value.length >= 12) {
    value = "0" + value.slice(2);
  }
  return value;
}

function isMobilePhone(raw) {
  return /^01[016789]\d{7,8}$/.test(normalizePhone(raw));
}

function formatBookingTime(time) {
  const parts = String(time || "").trim().split(":");
  const hour = parseInt(parts[0], 10);
  if (Number.isNaN(hour)) return String(time || "").trim();
  const minute = String(parts[1] || "00").padStart(2, "0");
  const period = hour >= 12 ? "PM" : "AM";
  let hour12 = hour % 12;
  if (hour12 === 0) hour12 = 12;
  return `${hour12}:${minute} ${period}`;
}

function formatLessonWhen(data) {
  const days = ["일", "월", "화", "수", "목", "금", "토"];
  let date = data && data.date && data.date.toDate ? data.date.toDate() : new Date();
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  const y = kst.getUTCFullYear();
  const m = String(kst.getUTCMonth() + 1).padStart(2, "0");
  const d = String(kst.getUTCDate()).padStart(2, "0");
  const weekday = days[kst.getUTCDay()];
  const time = formatBookingTime((data && data.time) || "");
  return `${y}.${m}.${d} (${weekday}) ${time}`.trim();
}

function solapiAuth(apiKey, apiSecret) {
  const date = new Date().toISOString();
  const salt = crypto.randomBytes(16).toString("hex");
  const signature = crypto
    .createHmac("sha256", apiSecret)
    .update(date + salt)
    .digest("hex");
  return `HMAC-SHA256 apiKey=${apiKey}, date=${date}, salt=${salt}, signature=${signature}`;
}

function sendSms({ to, text }) {
  const cfg = getSmsConfig();
  if (!cfg) {
    console.log("SMS skipped: Solapi 설정이 없습니다.");
    return Promise.resolve({ skipped: true });
  }
  const body = JSON.stringify({
    message: {
      to: normalizePhone(to),
      from: cfg.from,
      text,
    },
  });
  const auth = solapiAuth(cfg.apiKey, cfg.apiSecret);

  return new Promise((resolve) => {
    const req = https.request(
      {
        hostname: "api.solapi.com",
        path: "/messages/v4/send",
        method: "POST",
        headers: {
          Authorization: auth,
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(body),
        },
      },
      (res) => {
        let raw = "";
        res.on("data", (chunk) => (raw += chunk));
        res.on("end", () => {
          let json = {};
          try {
            json = JSON.parse(raw || "{}");
          } catch (_) {}
          if (res.statusCode >= 200 && res.statusCode < 300) {
            resolve({ ok: true, body: json });
          } else {
            console.error("SMS 전송 실패", res.statusCode, json);
            resolve({ ok: false, status: res.statusCode, body: json });
          }
        });
      }
    );
    req.on("error", (err) => {
      console.error("SMS 요청 오류", err);
      resolve({ ok: false, error: String(err) });
    });
    req.write(body);
    req.end();
  });
}

function alimtalkVariables(variables) {
  const out = {};
  const source = variables || {};
  for (const [key, value] of Object.entries(source)) {
    const name = String(key || "").trim();
    if (!name) continue;
    const token = name.startsWith("#{") ? name : `#{${name}}`;
    out[token] = String(value == null ? "" : value);
  }
  return out;
}

/** 카카오 알림톡. 문자 대체발송은 끄고(IP 제한), 승인 템플릿만 보낸다. */
function sendAlimtalk({ to, template, variables }) {
  const cfg = getAlimtalkConfig();
  if (!cfg) {
    console.log("Alimtalk skipped: Solapi 키/채널(pfId) 설정이 없습니다.");
    return Promise.resolve({ skipped: true });
  }
  const templateId = cfg.templates[template];
  if (!templateId) {
    console.log("Alimtalk skipped: 템플릿 ID 없음", template);
    return Promise.resolve({ skipped: true, template });
  }
  const body = JSON.stringify({
    message: {
      to: normalizePhone(to),
      type: "ATA",
      kakaoOptions: {
        pfId: cfg.pfId,
        templateId,
        disableSms: true,
        variables: alimtalkVariables(variables),
      },
    },
  });
  const auth = solapiAuth(cfg.apiKey, cfg.apiSecret);

  return new Promise((resolve) => {
    const req = https.request(
      {
        hostname: "api.solapi.com",
        path: "/messages/v4/send",
        method: "POST",
        headers: {
          Authorization: auth,
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(body),
        },
      },
      (res) => {
        let raw = "";
        res.on("data", (chunk) => (raw += chunk));
        res.on("end", () => {
          let json = {};
          try {
            json = JSON.parse(raw || "{}");
          } catch (_) {}
          if (res.statusCode >= 200 && res.statusCode < 300) {
            resolve({ ok: true, body: json, template });
          } else {
            console.error("Alimtalk 전송 실패", template, res.statusCode, json);
            resolve({ ok: false, status: res.statusCode, body: json, template });
          }
        });
      }
    );
    req.on("error", (err) => {
      console.error("Alimtalk 요청 오류", template, err);
      resolve({ ok: false, error: String(err), template });
    });
    req.write(body);
    req.end();
  });
}

async function writeNotification({ userId, title, body, type, bookingId }) {
  if (!userId) return;
  await admin.firestore().collection("notifications").add({
    userId,
    title,
    body,
    type,
    bookingId: bookingId || "",
    read: false,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

async function memberPhone(userId, fallback) {
  if (isMobilePhone(fallback)) return normalizePhone(fallback);
  if (!userId) return "";
  const snap = await admin.firestore().collection("members").doc(userId).get();
  const phone = snap.exists ? String((snap.data() || {}).phone || "") : "";
  return isMobilePhone(phone) ? normalizePhone(phone) : "";
}

async function teacherPhone(teacherUid) {
  if (!teacherUid) return "";
  const snap = await admin.firestore().collection("admins").doc(teacherUid).get();
  const phone = snap.exists ? String((snap.data() || {}).phone || "") : "";
  return isMobilePhone(phone) ? normalizePhone(phone) : "";
}

exports.onWeekBookingCreated = functions
  .region("asia-northeast3")
  .firestore.document("week_bookings/{bookingId}")
  .onCreate(async (snap, context) => {
    const data = snap.data() || {};
    const teacherUid = String(data.teacherId || data.nativeTeacherUid || "");
    const when = formatLessonWhen(data);
    const student = String(data.memberName || data.email || "수강생");
    const title = "새 수업 예약";
    const body = `${student}님이 ${when} 화상수업을 신청했습니다. 스케줄에서 확인해 주세요.`;
    if (teacherUid) {
      await writeNotification({
        userId: teacherUid,
        title,
        body,
        type: "booking_requested",
        bookingId: context.params.bookingId,
      });
      const phone = await teacherPhone(teacherUid);
      if (phone) {
        await sendSms({
          to: phone,
          text: `[글림교육] ${student}님의 ${when} 수업 예약이 들어왔습니다. 스케줄에서 확인해 주세요.`,
        });
      }
    }
    await grantQuizResultReaders(data);
  });

async function grantQuizResultReaders(data) {
  const userId = String((data && data.userId) || "");
  if (!userId) return;
  const teachers = [
    String((data && data.teacherId) || ""),
    String((data && data.nativeTeacherUid) || ""),
  ];
  const seen = {};
  for (const teacherUid of teachers) {
    if (!teacherUid || seen[teacherUid]) continue;
    seen[teacherUid] = true;
    await admin.firestore().collection("quiz_result_readers").doc(teacherUid + "_" + userId).set({
      teacherId: teacherUid,
      userId: userId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  }
}

exports.grantQuizResultReader = functions
  .region("asia-northeast3")
  .firestore.document("week_bookings/{bookingId}")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    await grantQuizResultReaders(change.after.data() || {});
    return null;
  });

function scheduledAtFromBooking(data) {
  if (data && data.scheduledAt && typeof data.scheduledAt.toDate === "function") {
    return data.scheduledAt.toDate();
  }
  const date = data && data.date && data.date.toDate ? data.date.toDate() : null;
  if (!date) return null;
  const parts = String((data && data.time) || "00:00").split(":");
  const hour = parseInt(parts[0], 10);
  const minute = parseInt(parts[1], 10);
  if (Number.isNaN(hour)) return null;
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  return new Date(
    Date.UTC(
      kst.getUTCFullYear(),
      kst.getUTCMonth(),
      kst.getUTCDate(),
      hour,
      Number.isNaN(minute) ? 0 : minute,
      0
    ) - 9 * 60 * 60 * 1000
  );
}

function sessionIdForBooking(bookingId) {
  return "booking_" + bookingId;
}

async function releaseOccupiedSlot(bookingId, booking) {
  const teacherUid = String(
    (booking && (booking.teacherId || booking.nativeTeacherUid)) || ""
  );
  const time = String((booking && booking.time) || "");
  const date = toJsDate(booking && booking.date);
  if (!teacherUid || !time || !date) return;
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  const y = kst.getUTCFullYear();
  const m = String(kst.getUTCMonth() + 1).padStart(2, "0");
  const d = String(kst.getUTCDate()).padStart(2, "0");
  const id = `${teacherUid}_${y}-${m}-${d}_${time.replace(":", "")}`;
  const ref = admin.firestore().collection("teacher_occupied_slots").doc(id);
  const snap = await ref.get();
  if (!snap.exists) return;
  const stored = String((snap.data() || {}).bookingId || "");
  if (stored && stored !== bookingId) return;
  await ref.delete();
}

async function ensureSessionForBooking(bookingId, data) {
  const sessionId = sessionIdForBooking(bookingId);
  const ref = admin.firestore().collection("online_sessions").doc(sessionId);
  const existing = await ref.get();
  if (existing.exists) {
    if (!data.sessionId) {
      await admin.firestore().collection("week_bookings").doc(bookingId).update({
        sessionId,
      });
    }
    return sessionId;
  }

  const courseId = String((data && data.courseId) || "");
  const weekNumber = Number((data && data.weekNumber) || 0);
  const memberName = String((data && data.memberName) || "").trim();
  const weekTitle = String((data && data.weekTitle) || "")
    .trim()
    .replace(/(\d+)\s*주차/g, "$1회차");
  const teacherUid = String((data && (data.teacherId || data.nativeTeacherUid)) || "");
  const titleParts = [];
  if (memberName) titleParts.push(memberName);
  if (weekNumber > 0) titleParts.push(weekNumber + "회차");
  if (
    weekTitle &&
    weekTitle !== weekNumber + "주차" &&
    weekTitle !== weekNumber + "회차"
  ) {
    titleParts.push(weekTitle);
  }
  titleParts.push("화상수업");
  const scheduled = scheduledAtFromBooking(data);

  await ref.set({
    courseId,
    title: titleParts.join(" · "),
    order: weekNumber > 0 ? weekNumber : 1,
    meetingUrl:
      "https://meet.jit.si/GleamIsland-" +
      courseId +
      "-" +
      (String((data && data.meetingBookingId) || "").trim() || bookingId),
    isLive: false,
    scheduledAt: scheduled ? admin.firestore.Timestamp.fromDate(scheduled) : null,
    bookingId,
    userId: String((data && data.userId) || ""),
    teacherId: teacherUid,
    memberName,
    weekNumber,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await admin.firestore().collection("week_bookings").doc(bookingId).set(
    {
      sessionId,
      scheduledAt: scheduled
        ? admin.firestore.Timestamp.fromDate(scheduled)
        : admin.firestore.FieldValue.delete(),
      reminderSent: false,
    },
    { merge: true }
  );
  return sessionId;
}

exports.onWeekBookingUpdated = functions
  .region("asia-northeast3")
  .firestore.document("week_bookings/{bookingId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    const bookingId = context.params.bookingId;

    if (after.status === "confirmed" && !after.sessionId) {
      await ensureSessionForBooking(bookingId, after);
    }

    if (before.status !== "cancelled" && after.status === "cancelled") {
      await releaseOccupiedSlot(bookingId, after);
      const sessionId = String(after.sessionId || sessionIdForBooking(bookingId));
      await admin.firestore().collection("online_sessions").doc(sessionId).set(
        {
          cancelled: true,
          isLive: false,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      const teacherUid = String(after.teacherId || after.nativeTeacherUid || "");
      const when = formatLessonWhen(after);
      const student = String(after.memberName || "수강생");
      if (teacherUid) {
        await writeNotification({
          userId: teacherUid,
          title: "수업 예약이 취소되었습니다",
          body: `${student}님이 ${when} 예약을 취소했습니다. 그 시간은 다시 열렸습니다.`,
          type: "booking_cancelled",
          bookingId,
        });
        const phone = await teacherPhone(teacherUid);
        if (phone) {
          await sendSms({
            to: phone,
            text: `[글림교육] ${student}님이 ${when} 예약을 취소했습니다. 그 시간은 다시 열렸습니다.`,
          });
        }
      }
      return null;
    }

    const timeChanged =
      before.status === after.status &&
      after.status === "confirmed" &&
      (String(before.time || "") !== String(after.time || "") ||
        formatLessonWhen(before) !== formatLessonWhen(after));
    if (timeChanged) {
      const userId = String(after.userId || "");
      const courseId = String(after.courseId || "");
      const weekNumber = Number(after.weekNumber || 0);
      if (userId && courseId && weekNumber > 0 && after.date) {
        const enrollments = await admin
          .firestore()
          .collection("enrollments")
          .where("userId", "==", userId)
          .where("courseId", "==", courseId)
          .get();
        for (const doc of enrollments.docs) {
          const plan = (doc.data() || {}).sessionPlan;
          if (!Array.isArray(plan)) continue;
          let changed = false;
          const next = plan.map((item) => {
            if (item && Number(item.weekNumber) === weekNumber) {
              changed = true;
              return { ...item, date: after.date, time: String(after.time || "") };
            }
            return item;
          });
          if (changed) {
            await doc.ref.update({
              sessionPlan: next,
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
          }
        }
      }
      const sessionId = String(after.sessionId || sessionIdForBooking(bookingId));
      const scheduled = scheduledAtFromBooking(after);
      if (scheduled) {
        await admin.firestore().collection("online_sessions").doc(sessionId).set(
          {
            scheduledAt: admin.firestore.Timestamp.fromDate(scheduled),
            bookingId,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }
      if (userId && after.rescheduleNote === "수강생 시간 변경 요청을 강사가 확정") {
        await writeNotification({
          userId,
          title: "시간 변경이 확정되었습니다",
          body: `강사가 시간 변경을 확인했습니다. 수업은 ${formatLessonWhen(after)}에 진행됩니다.`,
          type: "booking_confirmed",
          bookingId,
        });
      }
      return null;
    }

    if (before.status === after.status) return null;
    if (after.status !== "confirmed" && after.status !== "rejected") return null;

    const userId = String(after.userId || "");
    const when = formatLessonWhen(after);
    const confirmed = after.status === "confirmed";
    const title = confirmed ? "화상수업이 확정되었습니다" : "화상수업 예약이 거절되었습니다";
    const body = confirmed
      ? `${when} 화상수업이 확정되었습니다. 내 강의실에서 확인해 주세요.`
      : `${when} 예약이 거절되었습니다. 다른 시간을 다시 신청해 주세요.`;

    await writeNotification({
      userId,
      title,
      body,
      type: confirmed ? "booking_confirmed" : "booking_rejected",
      bookingId,
    });

    const phone = await memberPhone(userId, after.phone);
    if (phone) {
      await sendAlimtalk({
        to: phone,
        template: confirmed ? "booking_confirmed" : "booking_rejected",
        variables: { 일시: when },
      });
    } else {
      console.log("학생 연락처가 없어 알림톡을 건너뜁니다.", userId);
    }
    return null;
  });

exports.sendLessonReminders = functions
  .region("asia-northeast3")
  .pubsub.schedule("every 1 minutes")
  .timeZone("Asia/Seoul")
  .onRun(async () => {
    const now = Date.now();
    const from = admin.firestore.Timestamp.fromDate(
      new Date(now - 2 * 60 * 1000)
    );
    const to = admin.firestore.Timestamp.fromDate(
      new Date(now + 5 * 60 * 1000)
    );
    const snap = await admin
      .firestore()
      .collection("week_bookings")
      .where("scheduledAt", ">=", from)
      .where("scheduledAt", "<=", to)
      .get();

    let sent = 0;
    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (data.status !== "confirmed") continue;
      if (data.reminderSent === true) continue;

      await doc.ref.update({
        reminderSent: true,
        reminderSentAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const when = formatLessonWhen(data);
      const student = String(data.memberName || data.email || "수강생");
      const userId = String(data.userId || "");
      const teacherUid = String(data.teacherId || data.nativeTeacherUid || "");
      const studentBody = `5분 뒤 화상수업이 시작됩니다. ${when} 내 강의실에서 입장해 주세요.`;
      const teacherBody = `5분 뒤 ${student}님 화상수업이 시작됩니다. ${when} 호스트로 입장해 주세요.`;

      await writeNotification({
        userId,
        title: "화상수업 5분 전",
        body: studentBody,
        type: "lesson_reminder",
        bookingId: doc.id,
      });
      await writeNotification({
        userId: teacherUid,
        title: "화상수업 5분 전",
        body: teacherBody,
        type: "lesson_reminder",
        bookingId: doc.id,
      });

      const studentPhone = await memberPhone(userId, data.phone);
      if (studentPhone) {
        await sendAlimtalk({
          to: studentPhone,
          template: "lesson_reminder",
          variables: {
            안내: "5분 뒤 화상수업이 시작됩니다.",
            일시: when,
            행동: "내 강의실에서 입장해 주세요.",
          },
        });
      } else {
        console.log("학생 연락처가 없어 5분 전 알림톡을 건너뜁니다.", userId);
      }

      const staffPhone = await teacherPhone(teacherUid);
      if (staffPhone) {
        await sendAlimtalk({
          to: staffPhone,
          template: "lesson_reminder",
          variables: {
            안내: `5분 뒤 ${student}님 화상수업이 시작됩니다.`,
            일시: when,
            행동: "호스트로 입장해 주세요.",
          },
        });
      } else {
        console.log("강사 연락처가 없어 5분 전 알림톡을 건너뜁니다.", teacherUid);
      }
      sent += 1;
    }
    console.log("수업 5분 전 알림 처리", { matched: snap.size, sent });
    return null;
  });

function bookingIdFromSession(sessionId, session) {
  const fromField = String((session && session.bookingId) || "").trim();
  if (fromField) return fromField;
  const id = String(sessionId || "");
  if (id.startsWith("booking_")) return id.slice("booking_".length);
  return "";
}

async function loadBookingData(bookingId) {
  if (!bookingId) return {};
  try {
    const snap = await admin.firestore().collection("week_bookings").doc(bookingId).get();
    return snap.exists ? snap.data() || {} : {};
  } catch (_) {
    return {};
  }
}

async function ensureLessonRating({ bookingId, sessionId, session, status, extra }) {
  if (!bookingId) return null;
  const ref = admin.firestore().collection("lesson_ratings").doc(bookingId);
  const existing = await ref.get();
  const current = existing.exists ? existing.data() || {} : {};
  if (current.status === "rated") return ref;
  if (status === "pending" && current.status === "pending") return ref;
  if (status === "awaiting_feedback" && current.status === "pending") return ref;

  const booking = await loadBookingData(bookingId);
  const sessionData = session || {};
  const payload = {
    bookingId,
    teacherId: String(
      sessionData.teacherId ||
        booking.teacherId ||
        booking.nativeTeacherUid ||
        current.teacherId ||
        ""
    ),
    teacherName: String(
      (extra && extra.teacherName) ||
        sessionData.hostName ||
        booking.nativeTeacherName ||
        booking.assignedTeacherName ||
        current.teacherName ||
        ""
    ),
    userId: String(sessionData.userId || booking.userId || current.userId || ""),
    memberName: String(
      sessionData.memberName || booking.memberName || current.memberName || ""
    ),
    email: String(booking.email || current.email || ""),
    courseId: String(sessionData.courseId || booking.courseId || current.courseId || ""),
    courseTitle: String((extra && extra.courseTitle) || current.courseTitle || ""),
    weekId: String(booking.weekId || current.weekId || ""),
    weekNumber: Number(
      sessionData.weekNumber || booking.weekNumber || current.weekNumber || 0
    ),
    weekTitle: String(sessionData.title || booking.weekTitle || current.weekTitle || "")
      .trim()
      .replace(/(\d+)\s*주차/g, "$1회차"),
    date: booking.date || current.date || admin.firestore.FieldValue.serverTimestamp(),
    time: String(sessionData.time || booking.time || current.time || ""),
    sessionId: String(sessionId || current.sessionId || sessionIdForBooking(bookingId)),
    status,
    stars: Number(current.stars || 0),
    review: String(current.review || ""),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (!existing.exists) {
    payload.createdAt = admin.firestore.FieldValue.serverTimestamp();
  }
  if (status === "pending" && extra && extra.markFeedback) {
    payload.feedbackSubmittedAt = admin.firestore.FieldValue.serverTimestamp();
  }
  await ref.set(payload, { merge: true });
  return ref;
}

async function creditEnrollmentFromRating(rating, ratingId) {
  const bookingId = String((rating && rating.bookingId) || ratingId || "");
  const booking = await loadBookingData(bookingId);
  const userId = String((rating && rating.userId) || booking.userId || "");
  const courseId = String((rating && rating.courseId) || booking.courseId || "");
  const sessionId = String(
    (rating && rating.sessionId) || (bookingId ? sessionIdForBooking(bookingId) : "")
  );
  if (!userId || !courseId || !sessionId) {
    console.log("평가 이수 건너뜀: userId/courseId/sessionId 없음", ratingId);
    return { credited: false };
  }
  // 별점 문서에 회차가 비면 예약 문서에서 채운다.
  if (!Number((rating && rating.weekNumber) || 0) && Number(booking.weekNumber || 0) > 0) {
    rating = Object.assign({}, rating || {}, { weekNumber: Number(booking.weekNumber) });
  }

  const db = admin.firestore();
  const sessionRef = db.collection("online_sessions").doc(sessionId);
  const ratingRef = db.collection("lesson_ratings").doc(ratingId);
  const enrollSnap = await db
    .collection("enrollments")
    .where("userId", "==", userId)
    .get();
  let enrollmentRef = null;
  for (const doc of enrollSnap.docs) {
    if (String((doc.data() || {}).courseId || "") === courseId &&
        (doc.data() || {}).isActive !== false) {
      enrollmentRef = doc.ref;
      break;
    }
  }
  if (!enrollmentRef) {
    console.log("평가 이수 건너뜀: 수강 배정 없음", userId, courseId);
    return { credited: false };
  }

  const weekNumber = Number((rating && rating.weekNumber) || 0);
  let credited = false;
  let nextCompleted = 0;
  let totalSessions = 0;

  await db.runTransaction(async (tx) => {
    const ratingSnap = await tx.get(ratingRef);
    const ratingData = ratingSnap.exists ? ratingSnap.data() || {} : {};
    if (ratingData.sessionCredited === true) return;

    const sessionSnap = await tx.get(sessionRef);
    const session = sessionSnap.exists ? sessionSnap.data() || {} : {};
    if (session.sessionCredited === true) {
      tx.set(
        ratingRef,
        {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return;
    }

    const enrollSnapTx = await tx.get(enrollmentRef);
    if (!enrollSnapTx.exists) return;
    const enroll = enrollSnapTx.data() || {};
    const total = Number(enroll.totalSessions || 0);
    const current = Number(enroll.completedSessions || 0);
    totalSessions = total;
    if (total <= 0 || current >= total) {
      if (sessionSnap.exists) {
        tx.update(sessionRef, {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      tx.set(
        ratingRef,
        {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return;
    }

    // 평가 한 번은 이수 1회만 올린다.
    // 회차 번호까지 맞추면, 번호가 뒤로 밀린 수업 하나 때문에 진도가 건너뛴다.
    if (booking.status === "cancelled" || booking.status === "rejected") {
      tx.set(
        ratingRef,
        {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
          creditSkipped: "cancelled_booking",
        },
        { merge: true }
      );
      return;
    }
    const next = Math.min(current + 1, total);
    if (next <= current) {
      if (sessionSnap.exists) {
        tx.update(sessionRef, {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      tx.set(
        ratingRef,
        {
          sessionCredited: true,
          creditedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return;
    }
    nextCompleted = next;
    credited = true;
    tx.update(enrollmentRef, {
      completedSessions: next,
      remainingSessions: Math.max(0, total - next),
      lastSessionAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(enrollmentRef.collection("session_logs").doc(), {
      delta: 1,
      completedAfter: next,
      totalSessions: total,
      adminName: "수업 평가 완료",
      sessionId,
      bookingId,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    if (sessionSnap.exists) {
      tx.update(sessionRef, {
        sessionCredited: true,
        creditedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    tx.set(
      ratingRef,
      {
        sessionCredited: true,
        creditedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  return { credited, nextCompleted, totalSessions, weekNumber, userId, bookingId };
}

function ratingReminderText(rating) {
  const weekNumber = Number((rating && rating.weekNumber) || 0);
  const week = weekNumber > 0 ? `${weekNumber}회차` : "화상수업";
  return `${week} 강사 평가를 아직 하지 않았습니다. 사이트에서 별점 평가를 마치면 다음 회차가 열립니다.`;
}

async function sendRatingReminder(rating, ratingId, { reason }) {
  const userId = String((rating && rating.userId) || "");
  if (!userId) return false;
  const body = ratingReminderText(rating);
  await writeNotification({
    userId,
    title: "수업 평가 요청",
    body,
    type: "lesson_rating",
    bookingId: String((rating && rating.bookingId) || ratingId || ""),
  });
  const phone = await memberPhone(userId, rating && rating.phone);
  if (phone) {
    await sendSms({
      to: phone,
      text: `[글림교육] ${body}`,
    });
  } else {
    console.log("학생 연락처가 없어 평가 알림 SMS를 건너뜁니다.", userId, reason);
  }
  await admin
    .firestore()
    .collection("lesson_ratings")
    .doc(ratingId)
    .set(
      {
        lastReminderAt: admin.firestore.FieldValue.serverTimestamp(),
        reminderCount: Number((rating && rating.reminderCount) || 0) + 1,
        reminderReason: reason || "",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  return true;
}

async function notifyRatingOpened(bookingId) {
  if (!bookingId) return;
  const ref = admin.firestore().collection("lesson_ratings").doc(bookingId);
  const snap = await ref.get();
  if (!snap.exists) return;
  const rating = snap.data() || {};
  if (rating.openedNotifiedAt) return;
  if (rating.status !== "pending" && rating.status !== "awaiting_feedback") return;
  const userId = String(rating.userId || "");
  if (!userId) return;
  const weekNumber = Number(rating.weekNumber || 0);
  const week = weekNumber > 0 ? `${weekNumber}회차` : "화상수업";
  const teacher = String(rating.teacherName || "").trim() || "강사";
  await writeNotification({
    userId,
    title: "수업 평가 요청",
    body: `${week} 수업이 끝났습니다. ${teacher} 선생님 수업에 별점을 남겨 주세요. 평가를 마치면 다음 회차가 열립니다.`,
    type: "lesson_rating",
    bookingId,
  });
  await ref.set(
    {
      openedNotifiedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}

function isRatingReminderDue(rating, now) {
  if (!rating) return false;
  if (rating.status !== "pending" && rating.status !== "awaiting_feedback") {
    return false;
  }
  const last = toJsDate(rating.lastReminderAt);
  const created = toJsDate(rating.createdAt) || toJsDate(rating.feedbackSubmittedAt) || now;
  const anchor = last || created;
  return now.getTime() - anchor.getTime() >= 3 * 60 * 60 * 1000;
}

exports.onOnlineSessionUpdated = functions
  .region("asia-northeast3")
  .firestore.document("online_sessions/{sessionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (before.isLive !== true || after.isLive !== false) return null;
    const sessionId = context.params.sessionId;
    const bookingId = bookingIdFromSession(sessionId, after);
    if (!bookingId) {
      console.log("수업 종료 평가 게이트 건너뜀: bookingId 없음", sessionId);
      return null;
    }
    await ensureLessonRating({
      bookingId,
      sessionId,
      session: after,
      status: "pending",
    });
    await notifyRatingOpened(bookingId);
    return null;
  });

exports.sendWeeklyEnrollmentReminders = functions
  .region("asia-northeast3")
  .pubsub.schedule("0 10 * * 1")
  .timeZone("Asia/Seoul")
  .onRun(async () => {
    const db = admin.firestore();
    const now = new Date();
    const weekKey = isoWeekKeyKst(now);
    const { monday, sundayEnd } = kstWeekRange(now);
    const [enrollSnap, bookingSnap] = await Promise.all([
      db.collection("enrollments").get(),
      db.collection("week_bookings").get(),
    ]);

    const bookedThisWeek = new Set();
    for (const doc of bookingSnap.docs) {
      const data = doc.data() || {};
      if (data.status !== "pending" && data.status !== "confirmed") continue;
      const date = toJsDate(data.date) || toJsDate(data.scheduledAt);
      if (!date) continue;
      if (date < monday || date >= sundayEnd) continue;
      const userId = String(data.userId || "");
      if (userId) bookedThisWeek.add(userId);
    }

    let sent = 0;
    let backfilled = 0;
    for (const doc of enrollSnap.docs) {
      const data = doc.data() || {};
      if (data.isActive === false) continue;
      const userId = String(data.userId || "");
      if (!userId) continue;
      try {
        await syncMemberTeacherIfUnassigned(db, data);
      } catch (err) {
        console.error("카드 결제 수강생 강사 배정 동기화 실패", doc.id, err);
      }
      const total = Number(data.totalSessions || 0);
      const completed = Number(data.completedSessions || 0);
      const remaining =
        data.remainingSessions != null
          ? Number(data.remainingSessions)
          : Math.max(0, total - completed);
      if (remaining <= 0) continue;

      const updates = {};
      let expires = toJsDate(data.expiresAt);
      const start = toJsDate(data.createdAt) || now;
      if (!expires) {
        expires = expiresAtFromStart(start, total);
        updates.expiresAt = admin.firestore.Timestamp.fromDate(expires);
        backfilled += 1;
      }

      const already = String(data.lastWeeklyReminderWeek || "");
      if (expires.getTime() < startOfKstDay(now).getTime()) {
        if (already !== weekKey) {
          const title = "수강 기한이 지났습니다";
          const body = `수강 기한이 지나 내 강의실에 만료로 남아 있습니다. 남은 화상수업 ${remaining}회. 연장 결제 후 이어서 들을 수 있습니다.`;
          await writeNotification({
            userId,
            title,
            body,
            type: "enrollment_expired",
          });
          const phone = await memberPhone(userId, data.phone);
          if (phone) {
            await sendSms({
              to: phone,
              text: `[글림교육] ${body}`,
            });
          }
          updates.lastWeeklyReminderWeek = weekKey;
          updates.lastWeeklyReminderAt = admin.firestore.FieldValue.serverTimestamp();
        }
        if (Object.keys(updates).length > 0) {
          updates.updatedAt = admin.firestore.FieldValue.serverTimestamp();
          await doc.ref.update(updates);
        }
        continue;
      }

      const weeksLeft = remainingDeadlineWeeks(expires, now);
      const shouldAlways = weeksLeft <= 4;
      const hasBooking = bookedThisWeek.has(userId);
      const shouldSend = already !== weekKey && (shouldAlways || !hasBooking);

      if (!shouldSend) {
        if (Object.keys(updates).length > 0) {
          updates.updatedAt = admin.firestore.FieldValue.serverTimestamp();
          await doc.ref.update(updates);
        }
        continue;
      }

      let title = "이번 주 화상수업 예약";
      let body = `이번 주 화상수업 예약이 없습니다. 남은 ${remaining}회 · 기한 ${weeksLeft}주 남음. 내 강의실에서 예약해 주세요.`;
      if (weeksLeft <= 1) {
        title = "수강 기한이 이번 주까지입니다";
        body = `수강 기한이 이번 주까지입니다. 남은 화상수업 ${remaining}회. 지금 예약해 주세요.`;
      } else if (weeksLeft <= 4) {
        title = "수강 기한이 얼마 남지 않았습니다";
        body = `수강 기한이 ${weeksLeft}주 남았습니다. 남은 화상수업 ${remaining}회. 내 강의실에서 예약해 주세요.`;
      }

      await writeNotification({
        userId,
        title,
        body,
        type: "weekly_enrollment",
      });
      const phone = await memberPhone(userId, data.phone);
      if (phone) {
        await sendSms({
          to: phone,
          text: `[글림교육] ${body}`,
        });
      } else {
        console.log("학생 연락처가 없어 주간 알림 SMS를 건너뜁니다.", userId);
      }

      updates.lastWeeklyReminderWeek = weekKey;
      updates.lastWeeklyReminderAt = admin.firestore.FieldValue.serverTimestamp();
      updates.updatedAt = admin.firestore.FieldValue.serverTimestamp();
      await doc.ref.update(updates);
      sent += 1;
    }

    console.log("주간 수강 기한 알림", {
      enrollments: enrollSnap.size,
      sent,
      backfilled,
      weekKey,
    });
    return null;
  });

exports.onLessonFeedbackWritten = functions
  .region("asia-northeast3")
  .firestore.document("lesson_feedbacks/{feedbackId}")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    if (after.alertSentAt) return null;
    const userId = String(after.userId || "");
    if (!userId) return null;
    const before = change.before.exists ? change.before.data() || {} : null;
    if (before && String(before.content || "") === String(after.content || "")) {
      return null;
    }
    const teacher = String(after.teacherName || "").trim() || "강사";
    const weekNumber = Number(after.weekNumber || 0);
    const week = weekNumber > 0 ? `${weekNumber}회차` : "화상수업";
    const isNew = !change.before.exists;
    const bookingId = String(after.bookingId || change.after.id);
    const ratingSnap = await admin
      .firestore()
      .collection("lesson_ratings")
      .doc(bookingId)
      .get();
    const alreadyRated =
      ratingSnap.exists && String((ratingSnap.data() || {}).status || "") === "rated";
    await writeNotification({
      userId,
      title: "강사 피드백",
      body: isNew
        ? alreadyRated
          ? `${teacher} 선생님이 ${week} 피드백을 남겼습니다. 내 강의실에서 확인해 주세요.`
          : `${teacher} 선생님이 ${week} 피드백을 남겼습니다. 아직 별점 평가를 하지 않았다면 마쳐 주세요.`
        : `${teacher} 선생님이 ${week} 피드백을 수정했습니다. 내 강의실에서 확인해 주세요.`,
      type: "lesson_feedback",
      bookingId,
    });
    await change.after.ref.set(
      { alertSentAt: admin.firestore.FieldValue.serverTimestamp() },
      { merge: true }
    );
    const sessionId = String(after.sessionId || sessionIdForBooking(bookingId));
    const sessionSnap = await admin
      .firestore()
      .collection("online_sessions")
      .doc(sessionId)
      .get();
    const session = sessionSnap.exists ? sessionSnap.data() || {} : {};
    const classEnded = session.isLive === false && !!session.endedAt;
    if (classEnded) {
      await ensureLessonRating({
        bookingId,
        sessionId,
        session: after,
        status: "pending",
        extra: {
          teacherName: teacher,
          courseTitle: String(after.courseTitle || ""),
          markFeedback: true,
        },
      });
    }
    return null;
  });

exports.onLessonRatingWritten = functions
  .region("asia-northeast3")
  .firestore.document("lesson_ratings/{ratingId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    const before = change.before.exists ? change.before.data() || {} : {};
    const ratingId = context.params.ratingId;

    // 방금 rated가 됐거나, 예전에 rated인데 이수가 안 잡힌 문서를 보정한다.
    const needsCredit =
      after.status === "rated" && after.sessionCredited !== true;
    if (needsCredit) {
      const becameRated = before.status !== "rated";
      const result = await creditEnrollmentFromRating(after, ratingId);
      if (becameRated && result.credited) {
        const opened =
          result.nextCompleted < result.totalSessions
            ? result.nextCompleted + 1
            : 0;
        const label = result.weekNumber || result.nextCompleted;
        await writeNotification({
          userId: result.userId,
          title: "화상수업 이수",
          body: opened
            ? `${label}회차 평가를 마쳤습니다. ${opened}회차가 열렸습니다.`
            : `${label}회차 평가를 마쳤습니다. 전 회차를 모두 이수했습니다.`,
          type: "session_completed",
          bookingId: result.bookingId,
        });
      }
      return null;
    }

    const waitingForRating =
      after.status === "pending" || after.status === "awaiting_feedback";
    const justDismissed =
      waitingForRating &&
      after.dismissedAt &&
      !before.dismissedAt;
    if (justDismissed) {
      await sendRatingReminder(after, ratingId, { reason: "dismissed" });
    }
    return null;
  });

exports.sendRatingReminders = functions
  .region("asia-northeast3")
  .pubsub.schedule("every 15 minutes")
  .timeZone("Asia/Seoul")
  .onRun(async () => {
    const now = new Date();
    const snap = await admin
      .firestore()
      .collection("lesson_ratings")
      .where("status", "in", ["pending", "awaiting_feedback"])
      .get();
    let sent = 0;
    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (!isRatingReminderDue(data, now)) continue;
      const ok = await sendRatingReminder(data, doc.id, { reason: "scheduled" });
      if (ok) sent += 1;
    }

    // 별점은 있는데 이수 횟수가 안 오른 문서를 보정한다.
    const ratedSnap = await admin
      .firestore()
      .collection("lesson_ratings")
      .where("status", "==", "rated")
      .get();
    let repaired = 0;
    for (const doc of ratedSnap.docs) {
      const data = doc.data() || {};
      if (data.sessionCredited === true) continue;
      const result = await creditEnrollmentFromRating(data, doc.id);
      if (result.credited) repaired += 1;
    }
    console.log("수업 평가 재알림", { pending: snap.size, sent, repaired });
    return null;
  });

exports.talkConversationTopics = functions
  .region("asia-northeast3")
  .https.onCall(async () => {
    const items = await collectTalkTopics();
    return { items };
  });

const ASSIGNMENT_PHOTO_RETENTION_MS = 30 * MS_PER_DAY;

function assignmentPhotoExpireMs(data) {
  const expire = toJsDate(data && data.expireAt);
  if (expire) return expire.getTime();
  const created = toJsDate(data && data.createdAt);
  if (!created) return null;
  return created.getTime() + ASSIGNMENT_PHOTO_RETENTION_MS;
}

async function commitInChunks(ops) {
  const db = admin.firestore();
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    ops.slice(i, i + 400).forEach((op) => op(batch));
    await batch.commit();
  }
}

// 과제 사진은 올린 뒤 30일이 지나면 매일 새벽 3시 15분에 지운다.
exports.purgeExpiredAssignmentPhotos = functions
  .region("asia-northeast3")
  .pubsub.schedule("15 3 * * *")
  .timeZone("Asia/Seoul")
  .onRun(async () => {
    const db = admin.firestore();
    const now = Date.now();
    const enrollments = await db.collection("enrollments").get();
    let removed = 0;
    for (const enrollment of enrollments.docs) {
      const photos = await enrollment.ref.collection("assignment_photos").get();
      const expired = photos.docs.filter((photo) => {
        const at = assignmentPhotoExpireMs(photo.data() || {});
        return at != null && at <= now;
      });
      if (expired.length === 0) continue;
      const refs = new Set(
        expired.map((photo) => `assignment-photo:${enrollment.id}/${photo.id}`)
      );
      const progress = await enrollment.ref.collection("week_progress").get();
      const ops = [];
      for (const week of progress.docs) {
        const urls = (week.data() || {}).photoUrls;
        if (!Array.isArray(urls)) continue;
        const next = urls
          .map((url) => String(url))
          .filter((url) => !refs.has(url));
        if (next.length === urls.length) continue;
        ops.push((batch) => batch.update(week.ref, { photoUrls: next }));
      }
      expired.forEach((photo) => {
        ops.push((batch) => batch.delete(photo.ref));
      });
      await commitInChunks(ops);
      removed += expired.length;
    }
    console.log("만료된 과제 사진 삭제", removed);
    return null;
  });
