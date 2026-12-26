package com.roamresilient.macdeck.stage

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.Region
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.viewinterop.AndroidView
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.design.stageMotion
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.link.Vec
import kotlin.math.ceil
import kotlin.math.roundToInt

/**
 * The Mac's picture, with the pointer drawn on top.
 *
 * With [fillsWidth] it fills the width in a space too short for the whole picture, and follows the pointer up and down it.
 */
@Composable
fun MacScreen(session: MacSession, controller: ScreenController, modifier: Modifier = Modifier, fillsWidth: Boolean = false) {
    val fill = animateFloatAsState(if (fillsWidth) 1f else 0f, stageMotion(reducesMotion()), label = "fill")
    AndroidView(
        factory = { context ->
            MacScreenView(context, session::setVideoSurface).also { view ->
                view.pointer = session.pointer
                session.onPointer = view.onPointer
                controller.view = view
            }
        },
        modifier = modifier,
        onRelease = { view ->
            view.stopAnimating()
            // Another screen may have taken over already.
            if (session.onPointer === view.onPointer) session.onPointer = null
            if (controller.view === view) controller.view = null
        },
        update = { view ->
            view.pictureSize = session.pictureSize
            view.fill = fill.value
            val state = session.state
            view.pointWidth = state?.activeDisplay?.pointWidth?.toFloat()
            view.pointerImage = session.pointerImage
            view.showsPointer = state != null
        },
    )
}

/**
 * The picture has its own surface behind the window, which the phone's compositor scales and shows without redrawing anything
 * of ours. It keeps the size of the Mac's picture, and only its transform changes: when it's zoomed, when it follows the
 * pointer and when the phone folds. Transforms move in step with the window on every version of Android that we support.
 */
internal class MacScreenView(context: Context, onSurface: (Surface?) -> Unit) : FrameLayout(context) {
    private val density = resources.displayMetrics.density
    private val video = SurfaceView(context)
    private val cursor = CursorView(context)
    private val frame = PictureFrame()
    private var reset: ValueAnimator? = null

    val onPointer: (Vec) -> Unit = { pointer = it }

    var pointer = Vec(0.5, 0.5)
        set(value) {
            field = value
            place()
        }

    var zoom = 1f
        set(value) {
            stopAnimating()
            field = value
            place()
        }

    var pictureSize = IntSize.Zero
        set(value) {
            if (value == field || value.width <= 0 || value.height <= 0) return
            field = value
            video.holder.setFixedSize(value.width, value.height)
            requestLayout()
        }

    /** 0 shows the whole picture, 1 fills the width with it. */
    var fill = 0f
        set(value) {
            if (value == field) return
            field = value
            place()
        }

    /** The width of the Mac's display in points, which sets how big its pointer is drawn. */
    var pointWidth: Float? = null
        set(value) {
            if (value == field) return
            field = value
            place()
        }

    var pointerImage: MacSession.PointerImage? = null
        set(value) {
            if (value == field || value == null) return
            field = value
            cursor.show(CursorImage.of(value))
            place()
        }

    /** There's no pointer to show before the Mac has said anything. */
    var showsPointer = false
        set(value) {
            field = value
            cursor.visibility = if (value) VISIBLE else GONE
        }

    init {
        contentDescription = "Your Mac's screen"
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        video.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        cursor.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        cursor.visibility = GONE
        for (child in listOf(video, cursor)) {
            child.pivotX = 0f
            child.pivotY = 0f
            addView(child)
        }
        cursor.show(CursorImage.arrow)
        video.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = onSurface(holder.surface)
            // It's the same surface at another size, and the decoder doesn't need to start again for that.
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = Unit
            override fun surfaceDestroyed(holder: SurfaceHolder) = onSurface(null)
        })
    }

    fun resetZoom() {
        stopAnimating()
        reset = ValueAnimator.ofFloat(zoom, 1f).apply {
            duration = 350
            interpolator = PathInterpolator(0.2f, 0.9f, 0.2f, 1f)
            addUpdateListener { setZoomWhileAnimating(it.animatedValue as Float) }
            start()
        }
    }

    fun stopAnimating() {
        reset?.cancel()
        reset = null
    }

    private fun setZoomWhileAnimating(value: Float) {
        // Going through the property would end the animation.
        val animation = reset
        reset = null
        zoom = value
        reset = animation
    }

    fun displayPoint(x: Float, y: Float, source: View): Vec? {
        val from = IntArray(2).also(source::getLocationInWindow)
        val to = IntArray(2).also(::getLocationInWindow)
        val localX = x + from[0] - to[0]
        val localY = y + from[1] - to[1]
        // What's outside the view is cut off while zoomed.
        if (localX < 0 || localY < 0 || localX > width || localY > height) return null
        return frame.pointAt(localX, localY)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(getDefaultSize(0, widthMeasureSpec), getDefaultSize(0, heightMeasureSpec))
        video.measure(
            MeasureSpec.makeMeasureSpec(pictureSize.width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(pictureSize.height, MeasureSpec.EXACTLY),
        )
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        video.layout(0, 0, video.measuredWidth, video.measuredHeight)
        cursor.fit()
        place()
    }

    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        // Compose lets its views draw outside themselves, and a zoomed picture would.
        clipBounds = Rect(0, 0, width, height)
    }

    /**
     * Says that nothing here is see-through. A surface view otherwise claims its size before scaling, which reaches over the
     * controls, and Android would leave those out. The picture still shows through the hole the surface view cuts.
     */
    override fun gatherTransparentRegion(region: Region?): Boolean {
        if (region != null && width > 0 && height > 0) {
            val at = IntArray(2).also(::getLocationInWindow)
            region.op(at[0], at[1], at[0] + width, at[1] + height, Region.Op.DIFFERENCE)
        }
        return true
    }

    private fun place() {
        if (width == 0 || height == 0 || pictureSize.width == 0) return
        frame.place(width.toFloat(), height.toFloat(), pictureSize.width.toFloat(), pictureSize.height.toFloat(), zoom, fill, pointer)
        video.scaleX = frame.width / pictureSize.width
        video.scaleY = frame.height / pictureSize.height
        video.translationX = frame.left
        video.translationY = frame.top

        val image = cursor.image
        // How many of our pixels one of the Mac's points takes. Never so few that the pointer gets lost.
        val point = maxOf(frame.width / maxOf(pointWidth ?: 1512f, 1f), 0.62f * density)
        val scale = point / image.pixelsPerPoint
        cursor.scaleX = scale
        cursor.scaleY = scale
        cursor.translationX = frame.left + pointer.x.toFloat() * frame.width - image.hotX * scale
        cursor.translationY = frame.top + pointer.y.toFloat() * frame.height - image.hotY * scale
    }
}

/** Draws the pointer once. After that only its transform changes. */
private class CursorView(context: Context) : View(context) {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    lateinit var image: CursorImage
        private set

    fun show(image: CursorImage) {
        this.image = image
        fit()
        invalidate()
    }

    /** Its size is its own business, so a new shape doesn't lay out the whole stage again. */
    fun fit() = layout(0, 0, image.bitmap.width, image.bitmap.height)

    override fun onDraw(canvas: Canvas) = canvas.drawBitmap(image.bitmap, 0f, 0f, paint)
}

/** A pointer with its shadow already on it. The hot spot is in the bitmap's pixels. */
private class CursorImage(val bitmap: Bitmap, val pixelsPerPoint: Float, val hotX: Float, val hotY: Float) {
    companion object {
        /** Room for the shadow, in points. */
        private const val MARGIN = 5f

        fun of(pointer: MacSession.PointerImage): CursorImage {
            val source = pointer.image.asAndroidBitmap()
            val bitmap = if (source.config == Bitmap.Config.HARDWARE) source.copy(Bitmap.Config.ARGB_8888, false) else source
            return shadowed(bitmap, bitmap.width / maxOf(pointer.width, 1f), pointer.hotX, pointer.hotY)
        }

        /** What the pointer looks like until the Mac sends its own. */
        val arrow: CursorImage by lazy {
            val scale = 4f
            val bitmap = Bitmap.createBitmap((15 * scale).toInt(), (22 * scale).toInt(), Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap).apply { scale(scale, scale) }
            val shape = Path().apply {
                moveTo(1.5f, 1.5f)
                lineTo(1.5f, 17.7f)
                lineTo(5.2f, 14.2f)
                lineTo(7.8f, 20.2f)
                lineTo(10.4f, 19.1f)
                lineTo(7.8f, 13.2f)
                lineTo(12.9f, 13.2f)
                close()
            }
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeJoin = Paint.Join.ROUND }
            paint.color = Color.WHITE
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 2.4f
            canvas.drawPath(shape, paint)
            paint.color = Color.BLACK
            paint.style = Paint.Style.FILL
            canvas.drawPath(shape, paint)
            shadowed(bitmap, scale, 1.5f, 1.5f)
        }

        private fun shadowed(bitmap: Bitmap, pixelsPerPoint: Float, hotX: Float, hotY: Float): CursorImage {
            val margin = ceil(MARGIN * pixelsPerPoint)
            val blur = Paint().apply { maskFilter = BlurMaskFilter(3 * pixelsPerPoint, BlurMaskFilter.Blur.NORMAL) }
            val offset = IntArray(2)
            val shape = bitmap.extractAlpha(blur, offset)
            val room = (margin * 2).roundToInt()
            val result = Bitmap.createBitmap(bitmap.width + room, bitmap.height + room, Bitmap.Config.ARGB_8888)
            // Otherwise it would be resized for the phone's density when drawn.
            result.density = Bitmap.DENSITY_NONE
            val shade = Paint().apply {
                color = Color.BLACK
                alpha = 89
            }
            Canvas(result).apply {
                drawBitmap(shape, margin + offset[0], margin + offset[1] + 1.5f * pixelsPerPoint, shade)
                drawBitmap(bitmap, margin, margin, null)
            }
            shape.recycle()
            return CursorImage(result, pixelsPerPoint, margin + hotX * pixelsPerPoint, margin + hotY * pixelsPerPoint)
        }
    }
}
