package com.roamresilient.macdeck.store

import android.app.Activity
import android.content.Context
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.Purchase.PurchaseState
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.roamresilient.macdeck.BuildConfig
import java.util.concurrent.Executor

/** The unlock is a one-time purchase, so Google Play keeps the record and it follows someone's Google account. */
class PlayStore(context: Context, override val isTestBuild: Boolean = BuildConfig.INCLUDES_EVERYTHING) : Store {
    /** Play answers on threads of its own. */
    private val main: Executor = context.mainExecutor
    private val device = context.getSharedPreferences("store", Context.MODE_PRIVATE)
    private val trial = Trial(context.getSharedPreferences("trial", Context.MODE_PRIVATE), device)
    private var unlock: ProductDetails? = null
    private var access by mutableStateOf(
        Access(isTestBuild = isTestBuild, isUnlocked = device.getBoolean("isUnlocked", false), trialUsed = trial.used)
    )

    override val isOpen get() = access.isOpen
    override val daysLeft get() = access.daysLeft
    override val isUnlocked get() = isTestBuild || access.isUnlocked
    override val canStartTrial get() = access.canStartTrial
    override var price by mutableStateOf<String?>(null)
        private set
    override var isLoading by mutableStateOf(false)
        private set
    override var message by mutableStateOf<String?>(null)
        private set

    /** A test build never talks to Google Play. */
    private val client: BillingClient? = if (isTestBuild) null else {
        BillingClient.newBuilder(context)
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .setListener { result, purchases -> main.execute { finishBuying(result, purchases.orEmpty()) } }
            .build()
    }

    /** What to do once Play has answered, told whether it can be used. Null when nothing is waiting. */
    private var waiting: MutableList<(Boolean) -> Unit>? = null

    /** Also finds purchases made on another device, approved by a parent, or refunded. */
    override fun load() {
        if (client == null || isLoading) return
        isLoading = true
        refresh { isKnown, _ ->
            // Without knowing what was bought before, there's nothing to ask for.
            if (isKnown) loadPrice() else isLoading = false
        }
    }

    override fun checkTime() {
        trial.check(System.currentTimeMillis(), SystemClock.elapsedRealtime())
        access = access.copy(trialUsed = trial.used)
    }

    override fun startTrial() {
        message = null
        trial.start(System.currentTimeMillis(), SystemClock.elapsedRealtime())
        access = access.copy(trialUsed = trial.used)
    }

    override fun buy(activity: Activity) {
        val product = unlock ?: return
        message = null
        whenConnected { isConnected ->
            if (!isConnected) {
                message = FAILED
                return@whenConnected
            }
            val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(product)
            product.oneTimePurchaseOfferDetails?.offerToken?.takeIf { it.isNotEmpty() }?.let { item.setOfferToken(it) }
            val result = client!!.launchBillingFlow(
                activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item.build())).build()
            )
            if (result.responseCode != BillingResponseCode.OK) finishBuying(result, emptyList())
        }
    }

    override fun restore() {
        message = null
        if (client == null) return
        refresh { isKnown, isPending ->
            message = when {
                !isKnown -> "Google Play isn't answering. Try again in a moment."
                access.isUnlocked -> null
                isPending -> PENDING
                else -> "There's no earlier unlock on this Google account."
            }
        }
    }

    private fun finishBuying(result: BillingResult, purchases: List<Purchase>) {
        when (result.responseCode) {
            BillingResponseCode.OK -> {
                purchases.filter { it.isOwned }.takeIf { it.isNotEmpty() }?.let {
                    message = null
                    acknowledge(it)
                    remember(isUnlocked = true)
                }
                if (!access.isUnlocked && purchases.any { it.isPending }) message = PENDING
            }
            BillingResponseCode.USER_CANCELED -> Unit
            BillingResponseCode.ITEM_ALREADY_OWNED -> restore()
            BillingResponseCode.BILLING_UNAVAILABLE -> {
                message = FAILED
                offer(null)
            }
            else -> message = FAILED
        }
    }

    /** Asks Play what has been bought. If it can't say, what was known stays true. */
    private fun refresh(then: (isKnown: Boolean, isPending: Boolean) -> Unit) = whenConnected { isConnected ->
        if (!isConnected) return@whenConnected then(false, false)
        val everything = QueryPurchasesParams.newBuilder().setProductType(ProductType.INAPP).build()
        client!!.queryPurchasesAsync(everything) { result, purchases ->
            main.execute {
                val isKnown = result.responseCode == BillingResponseCode.OK
                if (isKnown) {
                    val owned = purchases.filter { it.isOwned }
                    acknowledge(owned)
                    remember(isUnlocked = owned.isNotEmpty())
                }
                then(isKnown, purchases.any { it.isPending })
            }
        }
    }

    private fun loadPrice() {
        val product = QueryProductDetailsParams.Product.newBuilder().setProductId(UNLOCK).setProductType(ProductType.INAPP).build()
        client!!.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()) { result, details ->
            main.execute {
                isLoading = false
                // An answer without the unlock means it isn't for sale here. No answer changes nothing.
                if (result.responseCode == BillingResponseCode.OK) offer(details.productDetailsList.firstOrNull { it.productId == UNLOCK })
            }
        }
    }

    private fun offer(product: ProductDetails?) {
        price = product?.oneTimePurchaseOfferDetails?.formattedPrice
        unlock = product.takeIf { price != null }
        access = access.copy(canBuy = price != null)
    }

    /** Kept here too, so the unlock works without a connection. */
    private fun remember(isUnlocked: Boolean) {
        access = access.copy(isUnlocked = isUnlocked)
        device.edit().putBoolean("isUnlocked", isUnlocked).apply()
    }

    /** Google Play refunds a purchase that nobody acknowledges within three days. If this fails, the next [refresh] tries again. */
    private fun acknowledge(purchases: List<Purchase>) = purchases.filter { !it.isAcknowledged }.forEach {
        client!!.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(it.purchaseToken).build()) {}
    }

    private val Purchase.isOwned get() = UNLOCK in products && purchaseState == PurchaseState.PURCHASED
    private val Purchase.isPending get() = UNLOCK in products && purchaseState == PurchaseState.PENDING

    private fun whenConnected(action: (Boolean) -> Unit) {
        val client = client ?: return
        if (client.isReady) return action(true)
        waiting?.let {
            it += action
            return
        }
        waiting = mutableListOf(action)
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) = answer(result.responseCode == BillingResponseCode.OK)
            override fun onBillingServiceDisconnected() = answer(false)
        })
    }

    private fun answer(isConnected: Boolean) = main.execute {
        val actions = waiting.orEmpty()
        waiting = null
        actions.forEach { it(isConnected) }
    }

    fun close() {
        client?.endConnection()
    }

    private companion object {
        const val UNLOCK = "com.roamresilient.macdeck.unlock"
        const val FAILED = "Google Play couldn't finish that. You can try again."
        const val PENDING = "Waiting for approval. MacDeck unlocks by itself when it comes."
    }
}
