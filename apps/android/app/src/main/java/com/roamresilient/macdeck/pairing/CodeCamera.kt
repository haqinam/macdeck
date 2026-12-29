package com.roamresilient.macdeck.pairing

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import android.view.TextureView
import java.util.concurrent.Executor

/** The camera's picture, which tells [onFound] about the first code in it. Needs the camera permission. */
@SuppressLint("ViewConstructor")
internal class CodeCameraView(context: Context, onFound: (String) -> Unit, onFailed: () -> Unit) : TextureView(context), TextureView.SurfaceTextureListener {
    // Both come from the camera's own thread.
    private val camera = CodeCamera(context, onFound = { post { if (!isOver) onFound(it) } }, onFailed = { post { if (!isOver) onFailed() } })
    private var isOver = false
    private var turns = -1

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        surfaceTextureListener = this
    }

    fun stop() {
        isOver = true
        camera.stop()
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        fit()
        if (!isOver) camera.start(texture)
    }

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) = fit()

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) {
        // Turning the device upside down doesn't change the size.
        if (display != null && display.rotation != turns) fit()
    }

    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        isOver = true
        // The camera may still be drawing into it.
        camera.stop(texture)
        return false
    }

    private fun fit() {
        val (pictureWidth, pictureHeight) = camera.size ?: return
        if (width == 0 || height == 0) return
        turns = display?.rotation ?: 0
        val fit = PreviewFit.of(width, height, pictureWidth, pictureHeight, camera.sensorDegrees, turns)
        setTransform(Matrix().apply {
            setScale(fit.scaleX, fit.scaleY, width / 2f, height / 2f)
            postRotate(fit.degrees, width / 2f, height / 2f)
        })
    }
}

/** Runs the camera and reads its pictures on a thread of its own, which ends with [stop]. */
private class CodeCamera(context: Context, private val onFound: (String) -> Unit, private val onFailed: () -> Unit) {
    private val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val id: String?
    private val features: CameraCharacteristics?
    val size: Pair<Int, Int>?
    val sensorDegrees: Int

    private val thread = HandlerThread("macdeck.camera")
    private val handler by lazy { Handler(thread.apply { start() }.looper) }
    private val executor = Executor { handler.post(it) }
    private val reader = CodeReader()

    // Only touched on the camera's thread.
    private var preview: Surface? = null
    private var pictures: ImageReader? = null
    private var device: CameraDevice? = null
    private var isOpening = false
    private var isStopped = false
    private var isDone = false

    init {
        // A camera that can't be asked is as good as none.
        val cameras = runCatching { manager.cameraIdList.map { it to manager.getCameraCharacteristics(it) } }.getOrDefault(emptyList())
        val best = cameras.firstOrNull { it.second[CameraCharacteristics.LENS_FACING] == CameraMetadata.LENS_FACING_BACK } ?: cameras.firstOrNull()
        id = best?.first
        features = best?.second
        sensorDegrees = features?.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        val sizes = features?.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val shown = sizes?.getOutputSizes(SurfaceTexture::class.java).orEmpty().toSet()
        size = PreviewFit.bestSize(sizes?.getOutputSizes(ImageFormat.YUV_420_888).orEmpty().filter { it in shown }.map { it.width to it.height })
    }

    fun start(texture: SurfaceTexture) {
        handler.post { if (!isStopped) attempt { open(texture) } }
    }

    /** Lets go of the camera, and then of [texture]. */
    fun stop(texture: SurfaceTexture? = null) {
        handler.post {
            isStopped = true
            close()
            texture?.release()
            // While it's opening, it still has to be closed.
            if (!isOpening) thread.quitSafely()
        }
    }

    @SuppressLint("MissingPermission")
    private fun open(texture: SurfaceTexture) {
        val (width, height) = checkNotNull(size)
        texture.setDefaultBufferSize(width, height)
        preview = Surface(texture)
        pictures = ImageReader.newInstance(width, height, ImageFormat.YUV_420_888, 2).apply { setOnImageAvailableListener(::look, handler) }
        isOpening = true
        try {
            manager.openCamera(checkNotNull(id), executor, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    isOpening = false
                    if (isStopped) return end(camera)
                    device = camera
                    attempt { watch(camera) }
                }

                override fun onDisconnected(camera: CameraDevice) = lose(camera)
                override fun onError(camera: CameraDevice, error: Int) = lose(camera)
            })
        } catch (error: Exception) {
            isOpening = false
            throw error
        }
    }

    private fun lose(camera: CameraDevice) {
        isOpening = false
        if (isStopped) end(camera) else {
            device = camera
            fail()
        }
    }

    private fun end(camera: CameraDevice) {
        camera.close()
        thread.quitSafely()
    }

    private fun watch(camera: CameraDevice) {
        val surfaces = listOf(checkNotNull(preview), checkNotNull(pictures).surface)
        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
            surfaces.forEach(::addTarget)
            val focus = features?.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: IntArray(0)
            if (CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE in focus) {
                set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                // Large cameras can't focus up close. Zoomed in, the code fills the frame from where they can.
                val zoom = features?.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
                if (zoom != null) set(CaptureRequest.CONTROL_ZOOM_RATIO, zoom.clamp(ZOOM))
            }
        }.build()
        val states = object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(session: CameraCaptureSession) {
                if (device != null) attempt { session.setRepeatingRequest(request, null, handler) }
            }

            override fun onConfigureFailed(session: CameraCaptureSession) = fail()
        }
        camera.createCaptureSession(SessionConfiguration(SessionConfiguration.SESSION_REGULAR, surfaces.map(::OutputConfiguration), executor, states))
    }

    private fun look(pictures: ImageReader) {
        if (isStopped || isDone) return
        val text = runCatching {
            pictures.acquireLatestImage()?.use { picture ->
                val plane = picture.planes[0]
                reader.read(plane.buffer, plane.rowStride, picture.width, picture.height)
            }
        }.getOrNull() ?: return
        isDone = true
        onFound(text)
    }

    private fun attempt(work: () -> Unit) {
        // Another app can take the camera at any moment, and then every call to it throws.
        try {
            work()
        } catch (_: Exception) {
            fail()
        }
    }

    private fun fail() {
        close()
        if (isStopped || isDone) return
        isDone = true
        onFailed()
    }

    private fun close() {
        device?.close()
        device = null
        pictures?.close()
        pictures = null
        preview?.release()
        preview = null
    }

    private companion object {
        const val ZOOM = 1.8f
    }
}
