package com.nurio.android.bridge

import android.view.Gravity
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.widget.NestedScrollView
import com.google.android.material.bottomsheet.BottomSheetBehavior
import com.google.android.material.bottomsheet.BottomSheetDialog
import com.google.android.material.button.MaterialButton
import com.google.android.material.color.MaterialColors
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

class BottomSheetComponent(
    name: String,
    private val bridgeDelegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, bridgeDelegate) {
    private var sheet: BottomSheetDialog? = null

    override fun onReceive(message: Message) {
        if (message.event != "open") return
        val menu = message.data<Menu>()
        val fragment = bridgeDelegate.destination.fragment
        val activity = fragment.activity
        if (menu == null || menu.items.isEmpty() || !fragment.isResumed ||
            activity == null || activity.isFinishing || activity.isDestroyed || sheet != null
        ) {
            respond(message, -2)
            return
        }

        val dialog = BottomSheetDialog(activity)
        val context = dialog.context
        val spacing = (16 * context.resources.displayMetrics.density).toInt()
        val rows = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(spacing, spacing, spacing, spacing)
        }
        rows.addView(TextView(context, null, 0, com.google.android.material.R.style.TextAppearance_Material3_TitleLarge).apply {
            text = menu.title
            setPadding(spacing, 0, spacing, spacing)
            isAccessibilityHeading = true
        })
        var selected = -1
        fun addAction(label: String, index: Int) {
            rows.addView(MaterialButton(context, null, androidx.appcompat.R.attr.borderlessButtonStyle).apply {
                text = label
                setTextColor(MaterialColors.getColor(this, com.google.android.material.R.attr.colorOnSurface))
                isAllCaps = false
                gravity = Gravity.CENTER_VERTICAL or Gravity.START
                minHeight = spacing * 3
                setOnClickListener {
                    selected = index
                    dialog.dismiss()
                }
            })
        }
        menu.items.forEachIndexed { index, label -> addAction(label, index) }
        addAction(menu.cancel, -1)

        val scroll = NestedScrollView(context).apply { addView(rows) }
        ViewCompat.setOnApplyWindowInsetsListener(scroll) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            // Material may already inset the sheet container.
            val parent = view.parent as android.view.View
            view.setPadding(
                (bars.left - parent.paddingLeft).coerceAtLeast(0), 0,
                (bars.right - parent.paddingRight).coerceAtLeast(0),
                (bars.bottom - parent.paddingBottom).coerceAtLeast(0)
            )
            insets
        }
        dialog.setContentView(scroll)
        dialog.behavior.state = BottomSheetBehavior.STATE_EXPANDED
        dialog.setOnDismissListener {
            sheet = null
            respond(message, selected)
        }
        try {
            sheet = dialog
            dialog.show()
        } catch (_: WindowManager.BadTokenException) {
            sheet = null
            respond(message, -2)
        }
    }

    override fun onStop() {
        sheet?.dismiss()
    }

    private fun respond(message: Message, index: Int) {
        val data = buildJsonObject { put("index", index) }
        replyWith(message.replacing(jsonData = data.toString()))
    }

    @Serializable
    data class Menu(val title: String, val items: List<String>, val cancel: String)
}
