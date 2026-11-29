package com.vidora.vidora

import android.content.*
import android.database.Cursor
import android.net.Uri
import android.os.*
import android.os.storage.StorageManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.*
import java.security.KeyStore
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec
import java.nio.ByteBuffer
import java.util.UUID

/** Each authenticated block binds the file ID, length and block number for seekable playback. */
object VaultFiles {
    private const val BLOCK = 65536
    private const val HEADER = 24L
    private const val ALIAS = "ibetoo.vault.v1"
    private val key by lazy {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS,null) as? SecretKey) ?: KeyGenerator.getInstance("AES","AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").setKeySize(256).build())
            generateKey()
        }
    }
    private fun aad(id:UUID,size:Long,index:Long) = ByteBuffer.allocate(32)
        .putLong(id.mostSignificantBits).putLong(id.leastSignificantBits).putLong(size).putLong(index).array()
    fun file(ctx:Context,path:String):File {
        val dir=File(ctx.filesDir,"vault").canonicalFile
        val f=File(path).canonicalFile
        require(f.parentFile==dir)
        return f
    }
    @Synchronized fun encrypt(input:InputStream,length:Long,logical:File) {
        require(length>0)
        val target=File(logical.path+".sealed")
        val tmp=File.createTempFile("encrypt-",".part",logical.parentFile)
        try {
            val data=DataInputStream(input)
            FileOutputStream(tmp).use { stream ->
                val out=DataOutputStream(BufferedOutputStream(stream))
                val id=UUID.randomUUID()
                out.writeLong(id.mostSignificantBits); out.writeLong(id.leastSignificantBits); out.writeLong(length)
                val buf=ByteArray(BLOCK)
                var offset=0L
                while(offset<length) {
                    val n=minOf(BLOCK.toLong(),length-offset).toInt()
                    data.readFully(buf,0,n)
                    val cipher=Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.ENCRYPT_MODE,key)
                    cipher.updateAAD(aad(id,length,offset/BLOCK))
                    out.write(cipher.iv); out.write(cipher.doFinal(buf,0,n))
                    offset+=n
                }
                check(data.read()==-1)
                out.flush(); stream.fd.sync()
            }
            check(tmp.renameTo(target))
        } finally { tmp.delete() }
    }
    @Synchronized fun migrate(logical:File):File {
        val sealed=File(logical.path+".sealed")
        if(logical.exists()) {
            if(!sealed.exists()) logical.inputStream().use { encrypt(it,logical.length(),logical) }
            check(logical.delete())
        }
        return sealed
    }
    class Reader(file:File):android.os.ProxyFileDescriptorCallback() {
        private val input=RandomAccessFile(file,"r")
        private val id=UUID(input.readLong(),input.readLong())
        private val size=input.readLong()
        private var cached=-1L
        private var block=ByteArray(0)
        init { require(size>0 && size<=input.length()); require(input.length()==HEADER+size+28*((size-1)/BLOCK+1)) }
        override fun onGetSize()=size
        @Synchronized override fun onRead(offset:Long,size:Int,data:ByteArray):Int {
            val count=minOf(size.toLong(),(this.size-offset).coerceAtLeast(0)).toInt()
            var done=0
            while(done<count) {
                val pos=offset+done
                val index=pos/BLOCK
                if(cached!=index) {
                    input.seek(HEADER+index*(BLOCK+28))
                    val iv=ByteArray(12).also(input::readFully)
                    val ciphertext=ByteArray(minOf(BLOCK.toLong(),this.size-index*BLOCK).toInt()+16).also(input::readFully)
                    val cipher=Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.DECRYPT_MODE,key,GCMParameterSpec(128,iv))
                    cipher.updateAAD(aad(id,this.size,index))
                    block=cipher.doFinal(ciphertext); cached=index
                }
                val start=(pos%BLOCK).toInt()
                val n=minOf(block.size-start,count-done)
                block.copyInto(data,done,start,start+n); done+=n
            }
            return done
        }
        override fun onRelease() { input.close(); block.fill(0) }
    }
}

class VaultProvider:ContentProvider() {
    private val worker by lazy { HandlerThread("vault-read").apply { start() } }
    override fun onCreate()=true
    override fun openFile(uri:Uri,mode:String):ParcelFileDescriptor {
        require(mode=="r")
        val ctx=requireNotNull(context)
        val name=requireNotNull(uri.lastPathSegment)
        require(File(name).name==name)
        val file=VaultFiles.file(ctx,File(File(ctx.filesDir,"vault"),name).path)
        val reader=VaultFiles.Reader(VaultFiles.migrate(file))
        return requireNotNull(ctx.getSystemService(StorageManager::class.java)).openProxyFileDescriptor(ParcelFileDescriptor.MODE_READ_ONLY,reader,Handler(worker.looper))
    }
    override fun getType(uri:Uri)=android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(uri.lastPathSegment?.substringAfterLast('.'))
    override fun query(uri:Uri,p:Array<out String>?,s:String?,a:Array<out String>?,o:String?):Cursor?=null
    override fun insert(uri:Uri,v:ContentValues?):Uri?=throw UnsupportedOperationException()
    override fun delete(uri:Uri,s:String?,a:Array<out String>?):Int=throw UnsupportedOperationException()
    override fun update(uri:Uri,v:ContentValues?,s:String?,a:Array<out String>?):Int=throw UnsupportedOperationException()
}
