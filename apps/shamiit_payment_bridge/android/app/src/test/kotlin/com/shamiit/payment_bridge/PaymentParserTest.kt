package com.shamiit.payment_bridge

import com.shamiit.payment_bridge.parser.BhimNotificationParser
import com.shamiit.payment_bridge.parser.GenericUpiNotificationParser
import com.shamiit.payment_bridge.parser.GooglePayNotificationParser
import com.shamiit.payment_bridge.parser.PaytmNotificationParser
import com.shamiit.payment_bridge.parser.PhonePeNotificationParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PaymentParserTest {

    @Test
    fun phonePe_parsesIncomingPaymentWithUtr() {
        val parser = PhonePeNotificationParser(context = null)
        assertTrue(parser.canHandle("com.phonepe.app"))
        val ev = parser.parse(
            "com.phonepe.app",
            "Payment Received",
            "NEHA has sent ₹2,000.50 to your account Ref: UPI/438729106731",
            1700000000000L
        )
        assertEquals("PAYMENT_RECEIVED", ev.eventType)
        assertEquals(200050L, ev.amountPaise)
        assertEquals("PhonePe", ev.sourceApp)
    }

    @Test
    fun phonePe_distinguishesOutgoingPayment() {
        val parser = PhonePeNotificationParser(context = null)
        val ev = parser.parse(
            "com.phonepe.app",
            "Money Sent",
            "You paid Rs 500 to Demo Store",
            1700000000000L
        )
        assertEquals("PAYMENT_SENT", ev.eventType)
        assertEquals(50000L, ev.amountPaise)
    }

    @Test
    fun googlePay_parsesRupeeAmount() {
        val parser = GooglePayNotificationParser(context = null)
        assertTrue(parser.canHandle("com.google.android.apps.nbu.paisa.user"))
        val ev = parser.parse(
            "com.google.android.apps.nbu.paisa.user",
            "Received ₹1,250.00",
            "Paid by Rahul Sharma",
            1700000000000L
        )
        assertEquals(125000L, ev.amountPaise)
        assertEquals("PAYMENT_RECEIVED", ev.eventType)
    }

    @Test
    fun paytm_parsesAmountInr() {
        val parser = PaytmNotificationParser(context = null)
        assertTrue(parser.canHandle("net.one97.paytm"))
        val ev = parser.parse(
            "net.one97.paytm",
            "Paytm",
            "Received INR 750.25 from Student Fee",
            1700000000000L
        )
        assertEquals(75025L, ev.amountPaise)
    }

    @Test
    fun bhim_and_generic_handleUnknownFormatsSafely() {
        val bhim = BhimNotificationParser(context = null)
        assertTrue(bhim.canHandle("in.org.npci.upiapp"))
        val generic = GenericUpiNotificationParser(context = null)
        val ev = generic.parse("com.example.bank", "Alert", "Credited Rs 99.99", 1700000000000L)
        assertEquals(9999L, ev.amountPaise)
    }
}
