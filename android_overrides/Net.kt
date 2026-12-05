package com.vidora.vidora

import okhttp3.ConnectionPool
import okhttp3.Dns
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.dnsoverhttps.DnsOverHttps
import java.net.Inet4Address
import java.net.InetAddress
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * The one HTTP client for every request the app itself makes (YouTube's JSON API, stream links, playback).
 * What it fixes compared with HttpURLConnection:
 *  - addresses are tried IPv4 first (a broken IPv6 route used to cost a whole connect time-out per request);
 *  - a slow or failing system DNS is backed up by DNS-over-HTTPS (Cloudflare, reached by its fixed address);
 *  - answers are cached for a few minutes and connections are kept alive and shared (HTTP/2 where offered).
 */
object Net {
    private class Cached(val list: List<InetAddress>, val at: Long)

    private val cache = ConcurrentHashMap<String, Cached>()
    private val lookups = Executors.newCachedThreadPool()
    private const val TTL_MS = 5 * 60_000L

    private val bootstrap: OkHttpClient by lazy {
        OkHttpClient.Builder().connectTimeout(3, TimeUnit.SECONDS).readTimeout(3, TimeUnit.SECONDS).build()
    }

    private val doh: DnsOverHttps by lazy {
        DnsOverHttps.Builder()
            .client(bootstrap)
            .url("https://cloudflare-dns.com/dns-query".toHttpUrl())
            .bootstrapDnsHosts(InetAddress.getByName("1.1.1.1"), InetAddress.getByName("1.0.0.1"))
            .includeIPv6(false)
            .build()
    }

    private fun ordered(list: List<InetAddress>) = list.sortedBy { if (it is Inet4Address) 0 else 1 }

    val dns = object : Dns {
        override fun lookup(hostname: String): List<InetAddress> {
            cache[hostname]?.let { if (System.currentTimeMillis() - it.at < TTL_MS) return it.list }
            val system = lookups.submit<List<InetAddress>> { Dns.SYSTEM.lookup(hostname) }
            var result: List<InetAddress>? = null
            try {
                result = system.get(2500, TimeUnit.MILLISECONDS)
            } catch (_: TimeoutException) {
                // slow system DNS: ask DNS-over-HTTPS meanwhile, whichever answers first wins
                result = try { doh.lookup(hostname) } catch (_: Throwable) { null }
                if (result.isNullOrEmpty()) result = try { system.get(6, TimeUnit.SECONDS) } catch (_: Throwable) { null }
            } catch (_: Throwable) {
                result = try { doh.lookup(hostname) } catch (_: Throwable) { null }
            }
            if (result.isNullOrEmpty()) {
                cache[hostname]?.let { return it.list } // an old answer beats none
                throw UnknownHostException(hostname)
            }
            val sorted = ordered(result)
            cache[hostname] = Cached(sorted, System.currentTimeMillis())
            return sorted
        }
    }

    /** Short-lived API calls and link checks. */
    val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .dns(dns)
            .connectTimeout(5, TimeUnit.SECONDS)
            .readTimeout(12, TimeUnit.SECONDS)
            .writeTimeout(8, TimeUnit.SECONDS)
            .callTimeout(20, TimeUnit.SECONDS)
            .connectionPool(ConnectionPool(10, 5, TimeUnit.MINUTES))
            .retryOnConnectionFailure(true)
            .build()
    }

    /** Media streaming: no overall call time-out (a stream lasts as long as the video). */
    val stream: OkHttpClient by lazy {
        client.newBuilder().callTimeout(0, TimeUnit.SECONDS).readTimeout(15, TimeUnit.SECONDS).build()
    }

    class Reply(val code: Int, val body: String)

    /** POSTs [json] and returns the status with the body text; never throws for a non-2xx answer. */
    internal fun postJson(url: String, json: String, headers: Map<String, String>, readMs: Int = 12000, search: SearchJob? = null): Reply {
        val req = Request.Builder().url(url)
            .post(json.toRequestBody("application/json".toMediaType()))
            .apply { headers.forEach { (k, v) -> header(k, v) } }
            .build()
        val c = client.newBuilder().readTimeout(readMs.toLong(), TimeUnit.MILLISECONDS).build()
        val call = c.newCall(req)
        search?.attach(call)
        call.execute().use { r -> return Reply(r.code, r.body?.string() ?: "") }
    }

    /** True when [url] answers a one-byte range request with the given identity. */
    fun reachable(url: String, ua: String): Boolean = try {
        val req = Request.Builder().url(url).header("User-Agent", ua).header("Range", "bytes=0-1").build()
        client.newBuilder().callTimeout(6, TimeUnit.SECONDS).build().newCall(req).execute().use { it.code in 200..206 }
    } catch (_: Throwable) { false }
}
