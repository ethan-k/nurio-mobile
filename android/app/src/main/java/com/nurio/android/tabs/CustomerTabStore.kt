package com.nurio.android.tabs

import android.content.Context
import androidx.core.content.edit

/** Keeps the last reported list for the next launch, so tabs never move while the app is open. */
internal class CustomerTabStore(private val context: Context) {
    private val preferences = context.getSharedPreferences("customer_tabs", Context.MODE_PRIVATE)

    fun load(): List<CustomerTab> = CustomerTab.decode(preferences.getString(KEY, null)) ?: standard()

    fun standard(): List<CustomerTab> = CustomerTab.standard(context::getString)

    fun save(tabs: List<CustomerTab>) {
        preferences.edit { putString(KEY, CustomerTab.encode(tabs)) }
    }

    private companion object {
        const val KEY = "tabs"
    }
}
