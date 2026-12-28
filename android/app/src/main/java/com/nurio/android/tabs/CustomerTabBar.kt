package com.nurio.android.tabs

import android.content.Context
import android.util.AttributeSet
import com.google.android.material.bottomnavigation.BottomNavigationView

/** Material stops at five items. The customer app has one more tab, without labels, so six fit. */
internal class CustomerTabBar(context: Context, attrs: AttributeSet?) : BottomNavigationView(context, attrs) {
    // Read by the superclass constructor, so this cannot come from a property.
    override fun getMaxItemCount(): Int = 6
}
