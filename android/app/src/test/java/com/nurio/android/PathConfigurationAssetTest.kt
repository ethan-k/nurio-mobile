package com.nurio.android

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PathConfigurationAssetTest {
    @Test
    fun `locale prefixes preserve bundled path configuration properties`() {
        val asset = listOf(
            File("src/main/assets/json/path-configuration.json"),
            File("app/src/main/assets/json/path-configuration.json")
        ).first(File::isFile)
        val rules = Json.parseToJsonElement(asset.readText()).jsonObject.getValue("rules").jsonArray
        val paths = listOf(
            "/orders/new",
            "/orders/new?event_id=12",
            "/orders/12/payment_summary",
            "/pass_packages/4/purchase",
            "/pass_packages/4/payment_summary",
            "/chat?lang=ko",
            "/events/12/chat",
            "/friendships/12/chat",
            "/clubs/seoul/chat",
            "/clubs/seoul/plans/9/chat",
            "/korean-program/cohorts/3/chat",
            "/events/12/participant_summary/play",
            "/events/12/participant_summary/play/taboo_duel?lang=ko",
            "/new",
            "/edit",
            "/settings",
        )
        val patternsByRule = rules.associateWith { rule ->
            rule.jsonObject.getValue("patterns").jsonArray.map { Regex(it.jsonPrimitive.content) }
        }
        fun propertiesFor(path: String) = rules.filter { rule ->
            patternsByRule.getValue(rule).any { it.containsMatchIn(path) }
        }.flatMap { rule ->
            rule.jsonObject.getValue("properties").jsonObject.entries
        }.associate { it.key to it.value }

        for (path in paths) {
            for (locale in listOf("en", "ko", "KO")) {
                val prefixed = "/$locale$path"
                assertEquals(prefixed, propertiesFor(path), propertiesFor(prefixed))
            }
        }
        patternsByRule.values.flatten().filter { it.pattern.startsWith("^") }.forEach { pattern ->
            val samples = paths.filter { pattern.containsMatchIn(it) }
            assertTrue("Missing sample for ${pattern.pattern}", samples.isNotEmpty())
            for (path in samples) {
                for (locale in listOf("en", "ko", "KO")) {
                    assertTrue("${pattern.pattern} must match /$locale$path", pattern.containsMatchIn("/$locale$path"))
                }
            }
        }
    }

    @Test
    fun `bundled path configuration keeps the native sign-in destinations out of modals`() {
        val asset = listOf(
            File("src/main/assets/json/path-configuration.json"),
            File("app/src/main/assets/json/path-configuration.json")
        ).firstOrNull(File::isFile)

        assertNotNull("Customer path configuration asset is missing", asset)

        val rules = Json.parseToJsonElement(asset!!.readText())
            .jsonObject
            .getValue("rules")
            .jsonArray

        assertTrue("Default Hotwire route rule is missing", rules.any { rule ->
            val properties = rule.jsonObject.getValue("properties").jsonObject
            properties["uri"]?.jsonPrimitive?.content == "hotwire://fragment/web"
        })

        // /auth/native/token_auth is visited on the main stack and redirects to
        // /signup for a brand-new account. A modal rule for that destination makes
        // Hotwire Native present /signup as a sheet on top of the main screen that
        // already rendered the same page, so the user sees the signup page twice.
        val modalPatterns = rules
            .filter { rule ->
                val properties = rule.jsonObject.getValue("properties").jsonObject
                properties["context"]?.jsonPrimitive?.content == "modal"
            }
            .flatMap { rule ->
                rule.jsonObject.getValue("patterns").jsonArray.map { it.jsonPrimitive.content }
            }

        listOf("/signup", "/login", "/auth/native/token_auth").forEach { path ->
            modalPatterns.forEach { pattern ->
                assertFalse(
                    "$path must not be presented as a modal, but modal pattern $pattern matches it",
                    Regex(pattern).containsMatchIn(path)
                )
            }
        }
    }

    @Test
    fun `checkout stays full screen so provider viewport controls remain usable`() {
        val asset = listOf(
            File("src/main/assets/json/path-configuration.json"),
            File("app/src/main/assets/json/path-configuration.json")
        ).first(File::isFile)
        val shared = listOf(
            File("../../shared/path-configuration.json"),
            File("../shared/path-configuration.json")
        ).first(File::isFile)
        val destinations = mapOf(
            "/orders/new" to "default",
            "/orders/new?event_id=34&lang=en&quantity=1&ticket_offer_id=4&step=tickets" to "default",
            "/orders/new?event_id=34&lang=ko" to "default",
            "/orders/42/payment_summary?lang=en" to "default",
            "/orders/42/payment_summary?lang=ko" to "default",
            "/pass_packages/4/purchase?lang=en" to "default",
            "/pass_packages/4/payment_summary" to "default",
            "/events/34/reviews/new" to "modal"
        )

        listOf(asset, shared).forEach { configuration ->
            val rules = Json.parseToJsonElement(configuration.readText()).jsonObject.getValue("rules").jsonArray
            destinations.forEach { (path, expectedContext) ->
                val properties = rules.filter { rule ->
                    rule.jsonObject.getValue("patterns").jsonArray.any {
                        Regex(it.jsonPrimitive.content).containsMatchIn(path)
                    }
                }.flatMap { rule ->
                    rule.jsonObject.getValue("properties").jsonObject.entries
                }.associate { it.key to it.value.jsonPrimitive.content }

                assertEquals("$configuration: $path", expectedContext, properties["context"])
                assertEquals(
                    "$configuration: $path fragment",
                    if (expectedContext == "modal") "hotwire://fragment/web/modal" else "hotwire://fragment/web",
                    properties["uri"]
                )
                if (expectedContext == "default") {
                    assertEquals("$configuration: $path refresh", "false", properties["pull_to_refresh_enabled"])
                }
            }
        }
    }

    @Test
    fun `chat and game screens disable pull to refresh and keep the default stack`() {
        val asset = listOf(
            File("src/main/assets/json/path-configuration.json"),
            File("app/src/main/assets/json/path-configuration.json")
        ).first(File::isFile)
        val shared = listOf(
            File("../../shared/path-configuration.json"),
            File("../shared/path-configuration.json")
        ).first(File::isFile)
        val fixedPaths = listOf(
            "/chat",
            "/chat?lang=ko",
            "/events/34/chat",
            "/events/34/chat?thread=7&lang=en",
            "/friendships/12/chat",
            "/clubs/seoul-runners/chat",
            "/clubs/seoul-runners/plans/9/chat",
            "/korean-program/cohorts/3/chat",
            "/events/34/participant_summary/play",
            "/events/34/participant_summary/play?keep_in_touch=1",
            "/events/34/participant_summary/play/taboo_duel?lang=ko"
        )
        val refreshablePaths = listOf("/events", "/events/34", "/chatbot", "/clubs/seoul-runners", "/events/34/participant_summary/games")

        listOf(asset, shared).forEach { configuration ->
            val rules = Json.parseToJsonElement(configuration.readText()).jsonObject.getValue("rules").jsonArray
            fun propertiesFor(path: String) = rules.filter { rule ->
                rule.jsonObject.getValue("patterns").jsonArray.any {
                    Regex(it.jsonPrimitive.content).containsMatchIn(path)
                }
            }.flatMap { rule ->
                rule.jsonObject.getValue("properties").jsonObject.entries
            }.associate { it.key to it.value.jsonPrimitive.content }

            fixedPaths.forEach { path ->
                val properties = propertiesFor(path)
                assertEquals("$configuration: $path refresh", "false", properties["pull_to_refresh_enabled"])
                assertEquals("$configuration: $path context", "default", properties["context"])
                assertEquals("$configuration: $path fragment", "hotwire://fragment/web", properties["uri"])
            }
            refreshablePaths.forEach { path ->
                assertEquals("$configuration: $path refresh", "true", propertiesFor(path)["pull_to_refresh_enabled"])
            }
        }
    }
}
