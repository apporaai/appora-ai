
import streamlit as st
import google.genai as genai
import streamlit.components.v1 as components
from supabase import create_client
import re
import json
import uuid
import requests
from datetime import datetime, timezone
from collections import Counter

ADMIN_EMAIL = "mahenderdeshwalia@gmail.com"

st.set_page_config(
    page_title="APPORA AI | AI App Builder for Small Businesses in India",
    page_icon="🚀",
    layout="centered"
)

# Public introduction for search engines and first-time visitors.
st.header("APPORA AI – Create Your Own Business App with AI")
st.text(
    "APPORA AI helps small businesses and creators build apps with AI, "
    "manage app data online, and create branded Android APKs without "
    "needing to write code. Explore the app maker and start building."
)

# -------------------------------
# SUPABASE CONNECTION
# -------------------------------

try:
    supabase = create_client(
        st.secrets["SUPABASE_URL"],
        st.secrets["SUPABASE_PUBLISHABLE_KEY"]
    )
except Exception:
    st.error("Supabase connection nahi ho paaya. Secrets check karein.")
    st.stop()


def call_customer_apk_function(function_name, payload):
    """Call an authenticated APPORA customer APK Edge Function."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/{function_name}",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {st.session_state.access_token}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        raise RuntimeError(result.get("error") or f"APK service error ({response.status_code})")
    return result


# -------------------------------
# GENERATED APP CLOUD DATA SUPPORT
# -------------------------------

def inject_appora_cloud_support(html, appora_app_id, app_name="Your App"):
    """Attach cloud helpers and an app-branded login panel."""
    config = json.dumps({
        "url": st.secrets["SUPABASE_URL"],
        "key": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
        "appId": appora_app_id,
        "appName": app_name or "Your App"
    })

    support_script = """
<!-- APPORA CLOUD START -->
<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>
<script>
(() => {
  const config = __APPORA_CONFIG__;
  if (!window.supabase || !window.supabase.createClient) {
    console.error("APPORA cloud library could not load.");
    document.addEventListener("DOMContentLoaded", () => {
      const blocked = document.createElement("div");
      blocked.style.cssText = "position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:24px;background:#071329;color:#fff;font:16px Arial,sans-serif;text-align:center";
      blocked.textContent = "APPORA secure login could not load. Please check your internet connection and refresh this app.";
      document.body.appendChild(blocked);
    });
    return;
  }

  const client = window.supabase.createClient(config.url, config.key, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true
    }
  });

  async function requireUser() {
    const result = await client.auth.getUser();
    if (result.error) throw result.error;
    if (!result.data.user) throw new Error("Please log in to save your data.");
    return result.data.user;
  }

  window.APPORA = {
    appId: config.appId,
    client,
    auth: {
      signUp: (email, password) => client.auth.signUp({
        email,
        password,
        options: {
          data: {
            account_type: "generated_app_user",
            appora_app_id: config.appId
          }
        }
      }),
      signIn: (email, password) => client.auth.signInWithPassword({ email, password }),
      resetPassword: (email) => {
        const pageUrl = window.location.href.split("#")[0];
        const options = /^https?:\/\//i.test(pageUrl) ? { redirectTo: pageUrl } : {};
        return client.auth.resetPasswordForEmail(email, options);
      },
      updatePassword: (password) => client.auth.updateUser({ password }),
      signOut: () => client.auth.signOut(),
      getUser: async () => {
        const result = await client.auth.getUser();
        if (result.error) throw result.error;
        return result.data.user;
      },
      onChange: (callback) => client.auth.onAuthStateChange(callback)
    },
    data: {
      list: async () => {
        const user = await requireUser();
        const result = await client.from("appora_app_data")
          .select("record_key,record_data,created_at,updated_at")
          .eq("app_id", config.appId)
          .eq("user_id", user.id)
          .order("created_at", { ascending: true });
        if (result.error) throw result.error;
        return result.data || [];
      },
      save: async (recordKey, recordData) => {
        const user = await requireUser();
        if (recordKey === undefined || recordKey === null || String(recordKey) === "") {
          throw new Error("A record key is required.");
        }
        const result = await client.from("appora_app_data").upsert({
          app_id: config.appId,
          user_id: user.id,
          record_key: String(recordKey),
          record_data: recordData,
          updated_at: new Date().toISOString()
        }, { onConflict: "app_id,user_id,record_key" });
        if (result.error) throw result.error;
        return true;
      },
      remove: async (recordKey) => {
        const user = await requireUser();
        const result = await client.from("appora_app_data").delete()
          .eq("app_id", config.appId)
          .eq("user_id", user.id)
          .eq("record_key", String(recordKey));
        if (result.error) throw result.error;
        return true;
      }
    }
  };

  // A built-in login gate protects every generated app, even if its AI-created
  // business interface does not implement its own authentication screen.
  document.addEventListener("DOMContentLoaded", async () => {
    const gate = document.createElement("div");
    gate.id = "appora-auth-gate";
    gate.innerHTML = `
      <style>
        #appora-auth-gate{position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:16px;background:rgba(5,13,29,.96);font-family:Inter,Arial,sans-serif;box-sizing:border-box;overflow-y:auto}
        #appora-auth-gate *{box-sizing:border-box}
        #appora-auth-gate .appora-auth-card{width:min(100%,390px);max-height:calc(100dvh - 32px);overflow-y:auto;padding:clamp(20px,5vw,28px);border:1px solid rgba(255,255,255,.55);border-radius:22px;background:#fff;color:#172033;box-shadow:0 24px 70px rgba(0,0,0,.38)}
        #appora-auth-gate .appora-auth-brand{width:42px;height:42px;margin:0 auto 12px;border-radius:14px;display:grid;place-items:center;background:linear-gradient(135deg,#2563eb,#0f766e);color:#fff;font-size:20px;font-weight:800}
        #appora-auth-gate h2{margin:0 0 7px;text-align:center;font-size:clamp(21px,5vw,25px);line-height:1.2;font-weight:800;letter-spacing:-.5px}
        #appora-auth-gate p{margin:0 0 18px;text-align:center;color:#647084;font-size:14px;line-height:1.45}
        #appora-auth-gate .appora-auth-tabs{display:grid;grid-template-columns:1fr 1fr;gap:5px;margin:0 0 16px;padding:4px;border-radius:12px;background:#eef2f7}
        #appora-auth-gate .appora-auth-tabs button{margin:0;padding:10px;border-radius:9px;background:transparent;color:#526075;font-size:14px}
        #appora-auth-gate .appora-auth-tabs button.active{background:#fff;color:#1d4ed8;box-shadow:0 1px 5px rgba(15,23,42,.12)}
        #appora-auth-gate label{display:block;margin:11px 0 5px;font-weight:650;font-size:13px;color:#334155}
        #appora-auth-gate input{width:100%;min-height:44px;padding:10px 12px;border:1px solid #d5dce6;border-radius:10px;background:#fff;font-size:16px;outline:none}
        #appora-auth-gate input:focus{border-color:#3b82f6;box-shadow:0 0 0 3px rgba(59,130,246,.12)}
        #appora-auth-gate button{width:100%;margin-top:12px;padding:12px;border:0;border-radius:10px;background:#2563eb;color:#fff;font-weight:700;font-size:15px;cursor:pointer}
        #appora-auth-gate .appora-auth-secondary{background:#0f766e}
        #appora-auth-gate .appora-auth-link{margin-top:9px;padding:7px;background:transparent;color:#2563eb;font-size:13px;font-weight:650}
        #appora-auth-gate #appora-auth-status{min-height:18px;margin-top:10px;color:#a16207;font-size:13px;line-height:1.4;text-align:center}
        #appora-logout{position:fixed;right:14px;top:14px;z-index:2147483646;border:0;border-radius:999px;padding:10px 14px;background:#172033;color:#fff;font-weight:700;cursor:pointer;display:none}
        @media(max-height:620px){#appora-auth-gate .appora-auth-card{padding:16px}#appora-auth-gate .appora-auth-brand{width:34px;height:34px;margin-bottom:8px}#appora-auth-gate p{margin-bottom:12px}#appora-auth-gate label{margin-top:8px}}
      </style>
      <div class="appora-auth-card">
        <div class="appora-auth-brand" aria-hidden="true">A</div>
        <h2>Login to Your App</h2>
        <p>Your business data is private to your account.</p>
        <div class="appora-auth-tabs" role="tablist" aria-label="Account access">
          <button id="appora-login-tab" class="active" type="button" role="tab" aria-selected="true">Sign In</button>
          <button id="appora-signup-tab" type="button" role="tab" aria-selected="false">Create Account</button>
        </div>
        <form id="appora-login-form">
          <label for="appora-login-email">Email</label>
          <input id="appora-login-email" type="email" autocomplete="email" required>
          <label for="appora-login-password">Password</label>
          <input id="appora-login-password" type="password" autocomplete="current-password" required>
          <button type="submit">Login</button>
        </form>
        <button id="appora-forgot-toggle" type="button" class="appora-auth-link">Forgot password?</button>
        <button id="appora-back-to-login" type="button" class="appora-auth-link" style="display:none">Back to sign in</button>
        <form id="appora-reset-form" style="display:none">
          <label for="appora-reset-email">Account Email</label>
          <input id="appora-reset-email" type="email" autocomplete="email" required>
          <button type="submit">Send Password Reset Link</button>
        </form>
        <form id="appora-update-password-form" style="display:none">
          <label for="appora-new-password">New Password</label>
          <input id="appora-new-password" type="password" minlength="8" autocomplete="new-password" required>
          <label for="appora-confirm-password">Confirm New Password</label>
          <input id="appora-confirm-password" type="password" minlength="8" autocomplete="new-password" required>
          <button type="submit">Update Password</button>
        </form>
        <form id="appora-signup-form" style="display:none">
          <label for="appora-signup-email">Email</label>
          <input id="appora-signup-email" type="email" autocomplete="email" required>
          <label for="appora-signup-password">Create password</label>
          <input id="appora-signup-password" type="password" minlength="6" autocomplete="new-password" required>
          <button class="appora-auth-secondary" type="submit">Create Account</button>
        </form>
        <div id="appora-auth-status" role="status" aria-live="polite"></div>
      </div>`;
    document.body.appendChild(gate);

    // Give every generated app its own recognizable login-panel heading.
    const safeAppName = String(config.appName || "Your App");
    gate.querySelector(".appora-auth-card h2").textContent = "Welcome to " + safeAppName;
    gate.querySelector(".appora-auth-card > p").textContent =
      "Sign in to continue to " + safeAppName + ". Your account data is protected.";

    const logout = document.createElement("button");
    logout.id = "appora-logout";
    logout.type = "button";
    logout.textContent = "Log out";
    document.body.appendChild(logout);

    const status = gate.querySelector("#appora-auth-status");
    const loginForm = gate.querySelector("#appora-login-form");
    const signupForm = gate.querySelector("#appora-signup-form");
    const resetForm = gate.querySelector("#appora-reset-form");
    const updatePasswordForm = gate.querySelector("#appora-update-password-form");
    const tabs = gate.querySelector(".appora-auth-tabs");
    const forgotButton = gate.querySelector("#appora-forgot-toggle");
    const backButton = gate.querySelector("#appora-back-to-login");
    const setAuthView = (view) => {
      loginForm.style.display = view === "login" ? "block" : "none";
      signupForm.style.display = view === "signup" ? "block" : "none";
      resetForm.style.display = view === "forgot" ? "block" : "none";
      updatePasswordForm.style.display = view === "update" ? "block" : "none";
      tabs.style.display = view === "forgot" || view === "update" ? "none" : "grid";
      forgotButton.style.display = view === "login" ? "block" : "none";
      backButton.style.display = view === "forgot" ? "block" : "none";
      gate.querySelector("#appora-login-tab").classList.toggle("active", view === "login");
      gate.querySelector("#appora-signup-tab").classList.toggle("active", view === "signup");
      gate.querySelector("#appora-login-tab").setAttribute("aria-selected", String(view === "login"));
      gate.querySelector("#appora-signup-tab").setAttribute("aria-selected", String(view === "signup"));
    };
    gate.querySelector("#appora-login-tab").addEventListener("click", () => { setAuthView("login"); status.textContent = ""; });
    gate.querySelector("#appora-signup-tab").addEventListener("click", () => { setAuthView("signup"); status.textContent = ""; });
    backButton.addEventListener("click", () => { setAuthView("login"); status.textContent = ""; });
    setAuthView("login");
    const setSignedIn = (signedIn) => {
      gate.style.display = signedIn ? "none" : "flex";
      logout.style.display = signedIn ? "block" : "none";
    };

    gate.querySelector("#appora-forgot-toggle").addEventListener("click", () => {
      const loginEmail = gate.querySelector("#appora-login-email").value.trim();
      if (loginEmail) gate.querySelector("#appora-reset-email").value = loginEmail;
      setAuthView("forgot");
      status.textContent = "Enter the email used for this account.";
    });

    gate.querySelector("#appora-reset-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const email = gate.querySelector("#appora-reset-email").value.trim();
      status.textContent = "Sending password reset link...";
      try {
        const result = await window.APPORA.auth.resetPassword(email);
        status.textContent = result.error
          ? result.error.message
          : "If this email has an account, a password reset link has been sent. Check your inbox and spam folder.";
      } catch (error) {
        status.textContent = error.message || "Could not send the reset link. Please try again.";
      }
    });

    gate.querySelector("#appora-update-password-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const password = gate.querySelector("#appora-new-password").value;
      const confirmPassword = gate.querySelector("#appora-confirm-password").value;
      if (password.length < 8) {
        status.textContent = "Password must be at least 8 characters.";
        return;
      }
      if (password !== confirmPassword) {
        status.textContent = "Passwords do not match.";
        return;
      }
      status.textContent = "Updating password...";
      try {
        const result = await window.APPORA.auth.updatePassword(password);
        if (result.error) {
          status.textContent = result.error.message;
        } else {
          status.textContent = "Password updated successfully. You can now continue using the app.";
          setAuthView("login");
        }
      } catch (error) {
        status.textContent = error.message || "Password update failed. Please try again.";
      }
    });

    gate.querySelector("#appora-login-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Logging in...";
      const email = gate.querySelector("#appora-login-email").value.trim();
      const password = gate.querySelector("#appora-login-password").value;
      try {
        const result = await window.APPORA.auth.signIn(email, password);
        status.textContent = result.error ? result.error.message : "Login successful.";
      } catch (error) {
        status.textContent = error.message || "Login failed. Please try again.";
      }
    });

    gate.querySelector("#appora-signup-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Creating account...";
      const email = gate.querySelector("#appora-signup-email").value.trim();
      const password = gate.querySelector("#appora-signup-password").value;
      try {
        const result = await window.APPORA.auth.signUp(email, password);
        if (result.error) {
          status.textContent = result.error.message;
        } else if (!result.data.session) {
          status.textContent = "Account created. Please confirm your email, then log in here.";
        } else {
          status.textContent = "Account created successfully.";
        }
      } catch (error) {
        status.textContent = error.message || "Account creation failed. Please try again.";
      }
    });

    logout.addEventListener("click", async () => {
      const result = await window.APPORA.auth.signOut();
      if (result.error) window.alert(result.error.message);
    });

    client.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY" && session) {
        gate.style.display = "flex";
        logout.style.display = "none";
        setAuthView("update");
        status.textContent = "Choose a new password for your account.";
        return;
      }
      setSignedIn(Boolean(session && session.user));
    });
    try {
      const user = await window.APPORA.auth.getUser();
      setSignedIn(Boolean(user));
    } catch (_error) {
      setSignedIn(false);
    }
  });
  // Automatically add APPORA AI attribution to every generated app.
  // Skip insertion when the app already contains this exact branding text.
  document.addEventListener("DOMContentLoaded", () => {
    const hasBranding = Array.from(document.querySelectorAll("body *")).some((element) => {
      return element.children.length === 0 &&
        /powered by appora ai/i.test(element.textContent || "");
    });
    if (hasBranding) return;

    const footer = document.createElement("div");
    footer.id = "appora-powered-by";
    footer.textContent = "Powered by APPORA AI";
    footer.style.cssText = "box-sizing:border-box;width:100%;margin:24px 0 0;padding:14px 12px;text-align:center;color:#8793a8;font:600 12px/1.5 Arial,sans-serif;letter-spacing:.3px;background:transparent;";
    document.body.appendChild(footer);
  });
})();
</script>
<!-- APPORA CLOUD END -->
""".replace("__APPORA_CONFIG__", config)

    # Replace an older injected block if an existing app is edited again.
    html = re.sub(
        r"<!-- APPORA CLOUD START -->.*?<!-- APPORA CLOUD END -->",
        "",
        html,
        flags=re.IGNORECASE | re.DOTALL
    )
    if re.search(r"</head\s*>", html, flags=re.IGNORECASE):
        return re.sub(
            r"</head\s*>",
            lambda match: support_script + chr(10) + match.group(0),
            html,
            count=1,
            flags=re.IGNORECASE
        )
    return re.sub(
        r"</body\s*>",
        lambda match: support_script + chr(10) + match.group(0),
        html,
        count=1,
        flags=re.IGNORECASE
    )


# -------------------------------
# SESSION STATE
# -------------------------------

if "access_token" not in st.session_state:
    st.session_state.access_token = None

if "refresh_token" not in st.session_state:
    st.session_state.refresh_token = None

if "my_apps" not in st.session_state:
    st.session_state.my_apps = []

if "generated_html" not in st.session_state:
    st.session_state.generated_html = ""

if "generated_app_name" not in st.session_state:
    st.session_state.generated_app_name = ""

if "generated_app_idea" not in st.session_state:
    st.session_state.generated_app_idea = ""

if "selected_app_id" not in st.session_state:
    st.session_state.selected_app_id = None

if "selected_appora_app_id" not in st.session_state:
    st.session_state.selected_appora_app_id = None

# Restore login session
if st.session_state.access_token and st.session_state.refresh_token:
    try:
        supabase.auth.set_session(
            st.session_state.access_token,
            st.session_state.refresh_token
        )
    except Exception:
        st.session_state.access_token = None
        st.session_state.refresh_token = None

# -------------------------------
# PROFESSIONAL APPORA DESIGN
# -------------------------------

st.markdown("""
<style>

.stApp {
    background: linear-gradient(135deg,#071329,#101b3c);
    color: white;
}

header,
#MainMenu,
footer,
.stDeployButton {
    display: none !important;
    visibility: hidden !important;
}

[data-testid="stToolbar"],
[data-testid="stFooter"],
[data-testid="stDecoration"],
[data-testid="stAppDeployButton"] {
    display: none !important;
    visibility: hidden !important;
}

.main .block-container {
    max-width: 900px;
    padding-top: 1.5rem;
    padding-bottom: 2rem;
}

.brand {
    text-align: center;
    padding: 20px 5px;
}

.brand h1 {
    font-size: 44px;
    font-weight: 900;
    color: white;
    margin-bottom: 5px;
}

.brand span {
    background: linear-gradient(90deg,#00d4ff,#a855f7);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
}

.tagline {
    color: #b8c8e8;
    font-size: 17px;
}

.panel {
    background: #142344;
    border: 1px solid #29436e;
    border-radius: 18px;
    padding: 20px;
    margin: 15px 0;
}

.stTextInput label,
.stTextArea label {
    color: white !important;
}

.stTextInput input,
.stTextArea textarea {
    background: #0b1730 !important;
    color: white !important;
    border: 1px solid #38527c !important;
    border-radius: 10px !important;
}

.stButton button,
.stDownloadButton button {
    background: linear-gradient(90deg,#087cff,#9333ea);
    color: white;
    border: none;
    border-radius: 12px;
    font-weight: bold;
    width: 100%;
    padding: 10px;
}

.stTabs [data-baseweb="tab"] {
    color: white;
}

.footer {
    text-align: center;
    color: #8da4c8;
    padding: 25px;
    font-size: 13px;
}

</style>
""", unsafe_allow_html=True)

# -------------------------------
# BRAND HEADER
# -------------------------------

st.markdown("""
<div class="brand">
    <h1>🚀 APPORA <span>AI</span></h1>
    <div class="tagline">AI App Maker</div>
    <p style="color:white;font-size:18px;">
        Build Your Ideas. Create Your Apps.
    </p>
</div>
""", unsafe_allow_html=True)

# Public Android APK download button (visible before login)
st.markdown("""
<div style="text-align:center;margin:12px 0 22px 0;">
  <a href="https://github.com/apporaai/appora-ai/releases/download/v1.0.1/app-debug.apk"
     style="display:inline-block;background:linear-gradient(90deg,#087cff,#9333ea);color:white;padding:13px 24px;border-radius:12px;text-decoration:none;font-weight:700;font-size:16px;">
     📥 Download APPORA AI Android App (APK)
  </a>
  <div style="color:#b8c8e8;font-size:13px;margin-top:7px;">Version 1.0.1 • Android</div>
</div>
""", unsafe_allow_html=True)


# -------------------------------
# PUBLIC PRODUCT ROADMAP
# -------------------------------

def render_public_roadmap():
    st.divider()
    st.markdown("## 🗺️ APPORA AI Product Roadmap")
    st.caption("Dekhein kaun-si capabilities abhi available hain aur kin par kaam chal raha hai.")

    status_styles = {
        "Live": "🟢",
        "In Development": "🟠",
        "Planned": "🔵",
        "Future": "⚪"
    }

    try:
        roadmap_response = (
            supabase.table("product_roadmap")
            .select("id,title,description,category,status,release_notes,updated_at,sort_order")
            .eq("is_published", True)
            .order("sort_order")
            .order("updated_at", desc=True)
            .execute()
        )
        roadmap_items = roadmap_response.data or []
    except Exception:
        st.info("Public roadmap jald available hoga. Team is section ko configure kar rahi hai.")
        return

    if not roadmap_items:
        st.info("APPORA AI ke naye feature updates yahan publish honge.")
        return

    for item in roadmap_items:
        status = item.get("status") or "Planned"
        with st.container(border=True):
            st.markdown(f"### {status_styles.get(status, '🔹')} {item.get('title') or 'Untitled feature'}")
            meta = " • ".join(part for part in [item.get("category"), status] if part)
            st.caption(meta)
            if item.get("description"):
                st.write(item["description"])
            if item.get("release_notes"):
                with st.expander("Update details"):
                    st.write(item["release_notes"])
            if item.get("updated_at"):
                st.caption(f"Last updated: {str(item['updated_at'])[:10]}")


# -------------------------------
# LOGIN AND SIGNUP
# -------------------------------

if not st.session_state.access_token:

    st.markdown("""
    <div class="panel">
        <h3 style="color:#48cfff;">
            Welcome to APPORA AI!
        </h3>
        <p style="color:#c5d4ef;">
            Apna account banayein aur AI se apps banana shuru karein.
        </p>
    </div>
    """, unsafe_allow_html=True)

    login_tab, signup_tab = st.tabs([
        "🔐 Login",
        "✨ Create Account"
    ])

    # LOGIN
    with login_tab:

        st.markdown("### Welcome Back")

        email = st.text_input(
            "Email Address",
            key="login_email",
            placeholder="Enter your Gmail"
        )

        password = st.text_input(
            "Password",
            type="password",
            key="login_password"
        )

        if st.button("Login", key="login_btn"):

            if not email.strip() or not password:
                st.warning("Email aur password bharein.")

            else:
                try:
                    response = supabase.auth.sign_in_with_password({
                        "email": email.strip(),
                        "password": password
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.success("Login successful!")
                        st.rerun()

                    else:
                        st.error("Login session nahi mila.")

                except Exception as e:
                    st.error(f"Login error: {e}")

    # FORGOT PASSWORD
    with st.expander("🔑 Forgot Password? Reset it using your email"):

        st.write("Enter your registered email. We will send a one-time reset code.")

        reset_email = st.text_input(
            "Registered Email Address",
            key="reset_email",
            placeholder="Enter your account email"
        )

        if st.button("📩 Send Reset Code", key="send_reset_code_btn"):

            if not reset_email.strip():
                st.warning("Please enter your registered email address.")
            else:
                try:
                    supabase.auth.reset_password_for_email(reset_email.strip())
                    st.session_state.password_reset_email = reset_email.strip()
                    st.success(
                        "If an APPORA account exists for this email, a reset code "
                        "has been sent. Please check your inbox and spam folder."
                    )
                except Exception:
                    # Keep the response generic so account existence is not disclosed.
                    st.success(
                        "If an APPORA account exists for this email, a reset code "
                        "has been sent. Please check your inbox and spam folder."
                    )

        if st.session_state.get("password_reset_email"):
            st.divider()
            st.markdown("**Enter the email code and choose a new password**")

            with st.form("complete_password_reset_form"):
                reset_code = st.text_input(
                    "8-digit email code",
                    max_chars=8,
                    placeholder="Enter 8-digit code from email"
                )
                reset_new_password = st.text_input(
                    "New Password",
                    type="password"
                )
                reset_confirm_password = st.text_input(
                    "Confirm New Password",
                    type="password"
                )
                complete_reset = st.form_submit_button("🔒 Reset Password")

            if complete_reset:
                if not reset_code.strip() or not reset_new_password:
                    st.warning("Email code aur naya password bharein.")
                elif len(reset_new_password) < 8:
                    st.warning("Naya password kam se kam 8 characters ka hona chahiye.")
                elif reset_new_password != reset_confirm_password:
                    st.warning("Dono passwords match nahi kar rahe.")
                else:
                    try:
                        reset_response = supabase.auth.verify_otp({
                            "email": st.session_state.password_reset_email,
                            "token": reset_code.strip(),
                            "type": "recovery"
                        })

                        if not reset_response.session:
                            st.error("Reset verification session nahi mila. Naya code mangwayein.")
                        else:
                            supabase.auth.set_session(
                                reset_response.session.access_token,
                                reset_response.session.refresh_token
                            )
                            supabase.auth.update_user({
                                "password": reset_new_password
                            })

                            st.session_state.access_token = reset_response.session.access_token
                            st.session_state.refresh_token = reset_response.session.refresh_token
                            st.session_state.pop("password_reset_email", None)
                            st.success("Password successfully reset ho gaya. Aap login ho gaye hain.")
                            st.rerun()

                    except Exception:
                        st.error(
                            "Code invalid ya expire ho gaya ho sakta hai. "
                            "Naya reset code mangwayein aur dobara try karein."
                        )

    # SIGNUP
    with signup_tab:

        st.markdown("### Create Your Account")

        new_name = st.text_input(
            "Your Name",
            key="signup_name",
            placeholder="Enter your name"
        )

        new_email = st.text_input(
            "Your Email Address",
            key="signup_email",
            placeholder="Enter your Gmail"
        )

        new_phone = st.text_input(
            "Mobile Number (Optional)",
            key="signup_phone",
            placeholder="Enter your mobile number"
        )

        new_password = st.text_input(
            "Create Password",
            type="password",
            key="signup_password"
        )

        confirm_password = st.text_input(
            "Confirm Password",
            type="password",
            key="confirm_password"
        )

        if st.button("Create My Account", key="signup_btn"):

            if not new_name.strip() or not new_email.strip() or not new_password:
                st.warning("Naam, email aur password bharein.")

            elif len(new_password) < 6:
                st.warning("Password kam se kam 6 characters ka hona chahiye.")

            elif new_password != confirm_password:
                st.warning("Dono passwords match nahi kar rahe.")

            else:
                try:
                    response = supabase.auth.sign_up({
                        "email": new_email.strip(),
                        "password": new_password,
                        "options": {
                            "data": {
                                "full_name": new_name.strip(),
                                "phone": new_phone.strip()
                            }
                        }
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.success("Account successfully ban gaya!")
                        st.rerun()

                    else:
                        st.success(
                            "Account request successful! "
                            "Apni Gmail inbox mein confirmation link check karein. "
                            "Confirmation ke baad Login karein."
                        )

                except Exception as e:
                    st.error(f"Signup error: {e}")

    # Keep the public roadmap below the login/signup panel for visitors.
    render_public_roadmap()

# -------------------------------
# CUSTOMER DASHBOARD
# -------------------------------

else:

    # CURRENT USER DETAILS
    try:
        user_response = supabase.auth.get_user()
        current_user = user_response.user

        if not current_user:
            st.error("Login session verify nahi ho paaya.")
            st.stop()

        current_user_id = current_user.id
        current_user_email = (current_user.email or "").lower()

        is_admin = current_user_email == ADMIN_EMAIL.lower()

        # Load this user's saved apps from Supabase on every app rerun.
        saved_apps_response = (
            supabase.table("user_apps")
            .select("*")
            .eq("user_id", current_user_id)
            .order("updated_at", desc=True)
            .execute()
        )
        st.session_state.my_apps = saved_apps_response.data or []

    except Exception as e:
        st.error(f"User verification / My Apps loading error: {e}")
        st.stop()

    st.markdown("""
    <div class="panel">
        <h2 style="color:#48cfff;">
            🎉 APPORA AI Dashboard
        </h2>
        <p style="color:#c5d4ef;">
            Welcome! Ab apne ideas ko apps mein badaliye.
        </p>
    </div>
    """, unsafe_allow_html=True)

    if st.button("🚪 Logout"):

        try:
            supabase.auth.sign_out()
        except Exception:
            pass

        st.session_state.access_token = None
        st.session_state.refresh_token = None
        st.session_state.my_apps = []
        st.session_state.generated_html = ""
        st.session_state.generated_app_name = ""
        st.session_state.generated_app_idea = ""
        st.session_state.selected_app_id = None
        st.session_state.selected_appora_app_id = None

        st.rerun()

    st.divider()

    st.markdown("### 🛠️ Create Your App")

    app_name = st.text_input(
        "Apne App ka naam likhein",
        placeholder="Example: My Shop Manager"
    )

    idea = st.text_area(
        "Kaisa app banana hai? Apni zaroorat likhein",
        placeholder="Example: Mujhe shop management app chahiye...",
        height=150
    )

    # GENERATE APP
    if st.button("🚀 Generate My App"):

        if not app_name.strip() or not idea.strip():
            st.warning("App ka naam aur zaroorat dono likhein.")
        else:
            try:
                api_key = st.secrets["GEMINI_API_KEY"]
                appora_app_id = str(uuid.uuid4())
                with st.spinner("APPORA AI aapka app bana raha hai..."):
                    client = genai.Client(api_key=api_key)
                    prompt = f"""
You are APPORA AI, an expert web app developer.
Create a complete, self-contained, mobile-friendly web application.

App name: {app_name}
User requirements:
{idea}

Unique APPORA app ID: {appora_app_id}

Mandatory APPORA login and cloud-data requirements:
- A built-in APPORA email/password Login and Sign Up gate is automatically injected into this HTML. Do not create a duplicate login form.
- The built-in gate blocks access until sign-in and provides a Log out button.
- Use ONLY the already-injected global JavaScript API window.APPORA. Do not create another Supabase client and do not hardcode credentials.
- CRITICAL: implement actual cloud persistence in every create, edit, delete, and page-load path. Merely displaying the built-in login gate is NOT sufficient.
- On initial page load, wait until window.APPORA.auth.getUser() returns a signed-in user, then call await window.APPORA.data.list() and render the returned records into the UI.
- Register window.APPORA.auth.onChange(async (event, session) => ...) and whenever a user signs in or the session is restored, call window.APPORA.data.list() again and refresh the visible UI. When signed out, clear in-memory business records and do not show cached records.
- For every new business record, create a stable unique string key (for example "customer:" + crypto.randomUUID()), then await window.APPORA.data.save(recordKey, completeRecordObject) BEFORE showing a success message. If save fails, show the actual error and do not claim it was saved.
- For every edit, await window.APPORA.data.save(existingRecordKey, updatedCompleteRecordObject) before updating the UI as saved. For every delete, await window.APPORA.data.remove(existingRecordKey) before removing it from the UI.
- The data.list() result is an array of rows shaped like {{ record_key, record_data, created_at, updated_at }}. Rebuild the app's business-record state from each row's record_data and preserve row.record_key for future edits/deletes.
- Do not use localStorage, sessionStorage, IndexedDB, or in-memory-only arrays as the source of truth for business records. In-memory state may be used only as a temporary display cache after cloud data is loaded.
- Do not write business records under unrelated keys or to any other table. Use window.APPORA.data.list(), window.APPORA.data.save(recordKey, recordObject), and window.APPORA.data.remove(recordKey) for ALL business data.
- Add visible loading, empty, and error states. Handle network and save errors visibly; never tell the user data was saved unless the cloud save succeeded.
- Keep the generated app's existing business features, make the layout responsive and touch-friendly, and make every visible button work.
- Never use a service-role key or any secret key. The injected client uses the public publishable key and row-level security.
- Before returning HTML, mentally trace and verify each flow: first login -> load list; add -> cloud save; reload -> cloud list; logout -> clear private UI; login again -> load same records; edit -> cloud update; delete -> cloud delete.
- Return one complete HTML document only, from <!DOCTYPE html> through </html>.
"""
                    response = client.models.generate_content(
                        model="gemini-3.8-flash",
                        contents=prompt
                    )
                    result = (response.text or "").strip()
                    result = re.sub(r"^\s*```(?:html)?\s*", "", result, flags=re.IGNORECASE)
                    result = re.sub(r"\s*```\s*$", "", result)
                    match = re.search(
                        r"<!DOCTYPE\s+html\b.*?</html\s*>",
                        result,
                        re.IGNORECASE | re.DOTALL
                    )
                    if not match:
                        st.error("AI se poora HTML document nahi mila. Dobara try karein.")
                    else:
                        html = match.group(0).strip()
                        if "<body" not in html.lower() or "</body>" not in html.lower():
                            st.error("HTML adhura lag raha hai, isliye save nahi kiya. Dobara generate karein.")
                        else:
                            # Explicitly request the inserted row back from Supabase.
                            # This confirms that the database accepted and returned the saved app.
                            html = inject_appora_cloud_support(html, appora_app_id, app_name.strip())
                            saved_app = (
                                supabase.table("user_apps")
                                .insert({
                                    "user_id": current_user_id,
                                    "app_name": app_name.strip(),
                                    "app_idea": idea.strip(),
                                    "html_content": html,
                                    "appora_app_id": appora_app_id
                                })
                                .select("*")
                                .execute()
                            )

                            if not saved_app.data:
                                raise RuntimeError(
                                    "Supabase ne app save hone ki confirmation nahi di. "
                                    "Table permissions aur database connection check karna hoga."
                                )

                            saved_row = saved_app.data[0]
                            st.session_state.generated_html = saved_row["html_content"]
                            st.session_state.generated_app_name = saved_row["app_name"]
                            st.session_state.generated_app_idea = saved_row.get("app_idea") or ""
                            st.session_state.selected_app_id = saved_row["id"]
                            st.session_state.selected_appora_app_id = saved_row["appora_app_id"]

                            # Reload the list from the database so My Apps immediately
                            # reflects the confirmed saved record.
                            refreshed_apps = (
                                supabase.table("user_apps")
                                .select("*")
                                .eq("user_id", current_user_id)
                                .order("updated_at", desc=True)
                                .execute()
                            )
                            st.session_state.my_apps = refreshed_apps.data or []

                            st.success("🎉 App database mein save ho gayi! My Apps mein mil jayegi.")
                            st.rerun()
            except Exception as e:
                st.error(f"App generate karne mein error: {e}")

    # EDIT GENERATED APP
    if st.session_state.generated_html:
        st.divider()
        st.markdown("### ✏️ Edit Your App")
        edit_request = st.text_area(
            "App mein kya badalna hai?",
            placeholder="Example: Login page add karo, button ka colour badlo, sales report feature jodo...",
            key="appora_edit_request",
            height=100
        )
        if st.button("💾 Apply Changes", key="apply_appora_edit"):
            if not edit_request.strip():
                st.warning("Pehle batayein ki app mein kya change karna hai.")
            else:
                try:
                    api_key = st.secrets["GEMINI_API_KEY"]
                    with st.spinner("APPORA AI aapke changes kar raha hai..."):
                        client = genai.Client(api_key=api_key)
                        edit_prompt = f"""
You are editing an existing web application.
App name: {st.session_state.generated_app_name}
Original requirements: {st.session_state.generated_app_idea}
Requested changes:
{edit_request}

Current complete HTML:
{st.session_state.generated_html}

APPORA cloud app ID: {st.session_state.selected_appora_app_id}
The generated app uses window.APPORA.auth and window.APPORA.data APIs for secure login and cloud persistence. Preserve these integrations and all existing cloud data operations. If the app does not yet have APPORA login and cloud data integration, add them now using the same API:
- auth.signUp(email, password), auth.signIn(email, password), auth.signOut(), auth.getUser(), auth.onChange(callback)
- data.list(), data.save(recordKey, recordObject), data.remove(recordKey)
Do not use localStorage for business records or credentials.

Return the FULL updated HTML document only, from <!DOCTYPE html> through </html>.
Keep existing working features unless the user explicitly asks to change them.
Keep all CSS and JavaScript inside this single HTML file.
Ensure every visible button and form works.
"""
                        response = client.models.generate_content(
                            model="gemini-3.8-flash",
                            contents=edit_prompt
                        )
                        result = (response.text or "").strip()
                        result = re.sub(r"^\s*```(?:html)?\s*", "", result, flags=re.IGNORECASE)
                        result = re.sub(r"\s*```\s*$", "", result)
                        match = re.search(
                            r"<!DOCTYPE\s+html\b.*?</html\s*>",
                            result,
                            re.IGNORECASE | re.DOTALL
                        )
                        if not match or "<body" not in match.group(0).lower() or "</body>" not in match.group(0).lower():
                            st.error("AI ne poora updated HTML nahi diya. Purana app surakshit hai; dobara try karein.")
                        else:
                            updated_html = match.group(0).strip()
                            if st.session_state.selected_appora_app_id:
                                updated_html = inject_appora_cloud_support(
                                    updated_html,
                                    st.session_state.selected_appora_app_id,
                                    st.session_state.generated_app_name
                                )
                            if st.session_state.selected_app_id:
                                updated_app = (
                                    supabase.table("user_apps")
                                    .update({
                                        "html_content": updated_html,
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    })
                                    .eq("id", st.session_state.selected_app_id)
                                    .eq("user_id", current_user_id)
                                    .select("id")
                                    .execute()
                                )
                                if not updated_app.data:
                                    raise RuntimeError(
                                        "Badlav screen par hue, lekin latest version database mein save nahi hua. "
                                        "App ko dobara kholkar check karein."
                                    )

                                refreshed_apps = (
                                    supabase.table("user_apps")
                                    .select("*")
                                    .eq("user_id", current_user_id)
                                    .order("updated_at", desc=True)
                                    .execute()
                                )
                                st.session_state.my_apps = refreshed_apps.data or []

                            st.session_state.generated_html = updated_html
                            st.success("Changes apply ho gaye aur latest version My Apps mein save ho gaya!")
                            st.rerun()
                except Exception as e:
                    st.error(f"Edit karne mein error: {e}")

        st.markdown("### 👀 App Preview")
        components.html(
            st.session_state.generated_html,
            height=700,
            scrolling=True
        )
        safe_name = re.sub(r"[^A-Za-z0-9_-]+", "_", st.session_state.generated_app_name).strip("_") or "APPORA_App"
        st.download_button(
            "📥 Download My App",
            data=st.session_state.generated_html.encode("utf-8"),
            file_name=f"{safe_name}.html",
            mime="text/html",
            key="download_generated_app"
        )

    # MY APPS
    st.divider()

    st.markdown("### 📱 My Apps")

    if st.session_state.my_apps:

        for app in st.session_state.my_apps:
            app_id = app["id"]
            with st.container(border=True):
                st.markdown(f"**📱 {app['app_name']}**")
                st.caption(f"Last updated: {app.get('updated_at', '')}")

                with st.expander("🎨 App Icon / Logo", expanded=False):
                    st.caption("Apni app ka PNG/JPG/WebP logo upload karein. Upload na karne par app ke naam aur kaam ke hisaab se automatic icon banega.")
                    icon_file = st.file_uploader(
                        "Upload app logo",
                        type=["png", "jpg", "jpeg", "webp"],
                        key=f"customer_app_icon_{app_id}",
                        help="Square image behtar rahegi. Maximum 5 MB."
                    )
                    if icon_file is not None and st.button("💾 Save Logo", key=f"save_customer_app_icon_{app_id}"):
                        icon_bytes = icon_file.getvalue()
                        if len(icon_bytes) > 5 * 1024 * 1024:
                            st.error("Logo 5 MB se chhota hona chahiye.")
                        else:
                            try:
                                icon_ext = "png" if icon_file.type == "image/png" else ("webp" if icon_file.type == "image/webp" else "jpg")
                                icon_path = f"{current_user_id}/{app_id}/launcher-icon.{icon_ext}"
                                with st.spinner("App logo save ho raha hai..."):
                                    supabase.storage.from_("customer-apps").upload(
                                        icon_path, icon_bytes,
                                        file_options={"content-type": icon_file.type, "upsert": "true"}
                                    )
                                    supabase.table("user_apps").update({
                                        "icon_storage_path": icon_path,
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    }).eq("id", app_id).eq("user_id", current_user_id).execute()
                                st.success("Logo save ho gaya. Agli APK build mein yahi icon aayega.")
                            except Exception as e:
                                st.error(f"Logo save nahi ho paya: {e}")
                    elif app.get("icon_storage_path"):
                        st.caption("Custom logo saved hai. Nayi APK banate waqt use hoga.")

                load_col, download_col, apk_col, delete_col = st.columns(4)

                with load_col:
                    if st.button("📂 Open / Edit", key=f"open_saved_app_{app_id}"):
                        saved_html = app["html_content"]
                        saved_appora_id = app.get("appora_app_id")
                        if saved_appora_id:
                            saved_html = inject_appora_cloud_support(
                                saved_html,
                                saved_appora_id,
                                app.get("app_name") or "Your App"
                            )
                        st.session_state.generated_html = saved_html
                        st.session_state.generated_app_name = app["app_name"]
                        st.session_state.generated_app_idea = app.get("app_idea") or ""
                        st.session_state.selected_app_id = app_id
                        st.session_state.selected_appora_app_id = app.get("appora_app_id")
                        st.rerun()

                with download_col:
                    safe_saved_name = re.sub(
                        r"[^A-Za-z0-9_-]+", "_", app["app_name"]
                    ).strip("_") or "APPORA_App"
                    download_html = app["html_content"]
                    saved_appora_id = app.get("appora_app_id")
                    if saved_appora_id:
                        download_html = inject_appora_cloud_support(
                            download_html,
                            saved_appora_id,
                            app.get("app_name") or "Your App"
                        )
                    st.download_button(
                        "📥 Download",
                        data=download_html.encode("utf-8"),
                        file_name=f"{safe_saved_name}.html",
                        mime="text/html",
                        key=f"download_saved_app_{app_id}"
                    )

                with apk_col:
                    if st.button("📦 Build APK", key=f"build_customer_apk_{app_id}"):
                        try:
                            with st.spinner("Aapki app ki APK build request bhej rahe hain..."):
                                build_result = call_customer_apk_function(
                                    "stage-customer-app-for-apk",
                                    {"app_id": app_id}
                                )
                            st.session_state.setdefault("customer_apk_jobs", {})[app_id] = build_result["job_id"]
                            st.session_state.setdefault("customer_apk_downloads", {}).pop(app_id, None)
                            st.success("APK build request bhej di gayi hai. Thodi der baad status check karein.")
                        except Exception as e:
                            st.error(f"APK request error: {e}")

                    job_id = st.session_state.get("customer_apk_jobs", {}).get(app_id)
                    if job_id:
                        if st.button("🔄 Check APK", key=f"check_customer_apk_{app_id}"):
                            try:
                                status_result = call_customer_apk_function(
                                    "get-customer-apk-status",
                                    {"job_id": job_id}
                                )
                                if status_result.get("status") == "completed":
                                    st.session_state.setdefault("customer_apk_downloads", {})[app_id] = status_result["download_url"]
                                    st.success("APK taiyar hai! Neeche Download APK link kholen.")
                                elif status_result.get("status") == "failed":
                                    st.error("APK build fail ho gaya. Dobara Build APK dabayein.")
                                    st.session_state.setdefault("customer_apk_jobs", {}).pop(app_id, None)
                                else:
                                    st.info(f"APK status: {status_result.get('status', 'queued')}. Thodi der baad phir check karein.")
                            except Exception as e:
                                st.error(f"APK status error: {e}")

                        download_url = st.session_state.get("customer_apk_downloads", {}).get(app_id)
                        if download_url:
                            st.markdown(f"[📥 Download APK]({download_url})")

                with delete_col:
                    if st.button("🗑️ Delete", key=f"delete_saved_app_{app_id}"):
                        try:
                            supabase.table("user_apps").delete().eq(
                                "id", app_id
                            ).eq(
                                "user_id", current_user_id
                            ).execute()

                            if st.session_state.selected_app_id == app_id:
                                st.session_state.selected_app_id = None
                                st.session_state.selected_appora_app_id = None
                                st.session_state.generated_html = ""
                                st.session_state.generated_app_name = ""
                                st.session_state.generated_app_idea = ""

                            st.success("App delete ho gaya.")
                            st.rerun()
                        except Exception as e:
                            st.error(f"App delete error: {e}")

    else:
        st.info("Abhi aapne koi app generate nahi kiya.")

    # -------------------------------
    # SUPPORT CHAT - CUSTOMER
    # -------------------------------

    st.divider()

    st.markdown("### 💬 Support & Feedback")

    st.write(
        "Koi sujhav, shikayat ya problem hai? "
        "Humein yahan message bhejein."
    )

    with st.form("customer_support_form", clear_on_submit=True):

        support_category = st.selectbox(
            "Message Category",
            [
                "Suggestion",
                "Complaint",
                "Technical Problem",
                "Other"
            ]
        )

        support_message = st.text_area(
            "Apna message likhein",
            placeholder="Yahan apna sujhav ya shikayat likhein..."
        )

        send_support = st.form_submit_button(
            "📨 Send Message"
        )

        if send_support:

            if not support_message.strip():
                st.warning("Pehle apna message likhein.")

            else:
                try:
                    supabase.table("support_messages").insert({
                        "user_id": current_user_id,
                        "category": support_category,
                        "message": support_message.strip()
                    }).execute()

                    st.success("Aapka message successfully bhej diya gaya!")

                    st.rerun()

                except Exception as e:
                    st.error(f"Message send error: {e}")

    # -------------------------------
    # CUSTOMER MESSAGE HISTORY
    # -------------------------------

    st.markdown("### 📩 My Support Messages")

    try:
        my_messages = (
            supabase.table("support_messages")
            .select("id,category,message,admin_reply,status,created_at")
            .eq("user_id", current_user_id)
            .order("created_at", desc=True)
            .execute()
        )

        if my_messages.data:

            for msg in my_messages.data:

                with st.container(border=True):

                    st.write("**Category:**", msg["category"])

                    st.write("**Your Message:**")
                    st.write(msg["message"])

                    st.write(
                        "**Status:**",
                        msg.get("status") or "Pending"
                    )

                    if msg.get("admin_reply"):

                        st.success(
                            "APPORA Admin Reply: "
                            + msg["admin_reply"]
                        )

                    else:
                        st.info("Admin ka reply abhi pending hai.")

        else:
            st.info("Abhi koi support message nahi hai.")

    except Exception as e:
        st.error(f"Message history error: {e}")

    # -------------------------------
    # ADMIN INBOX
    # -------------------------------

    if is_admin:

        st.divider()

        st.markdown("## 🛡️ APPORA Admin Dashboard")
        st.write("APPORA AI par register hue customers ki details.")


        # -------------------------------
        # PUBLIC ROADMAP MANAGEMENT
        # -------------------------------
        st.divider()
        with st.expander("🗺️ Manage Public Roadmap", expanded=True):
            st.write("Yahan se website aur customer dashboard par dikhne wale feature updates manage karein.")
            st.warning("Kisi feature ko Live tabhi karein jab woh customers ke liye sach mein implemented aur tested ho.")

            with st.form("roadmap_create_form", clear_on_submit=True):
                st.markdown("### Add Roadmap Feature")
                new_title = st.text_input("Feature name", key="roadmap_new_title")
                new_description = st.text_area("Short description", key="roadmap_new_description")
                new_category = st.text_input("Category", value="App Builder", key="roadmap_new_category")
                new_status = st.selectbox(
                    "Status",
                    ["In Development", "Planned", "Future", "Live"],
                    key="roadmap_new_status"
                )
                new_release_notes = st.text_area("Update details (optional)", key="roadmap_new_notes")
                new_sort_order = st.number_input("Display order (lower appears first)", min_value=0, max_value=10000, value=100, step=10, key="roadmap_new_order")
                new_is_published = st.checkbox("Publish publicly", value=False, key="roadmap_new_published")
                create_roadmap_item = st.form_submit_button("➕ Add Roadmap Feature")

            if create_roadmap_item:
                if not new_title.strip() or not new_description.strip():
                    st.warning("Feature name aur short description dono zaroori hain.")
                else:
                    try:
                        supabase.table("product_roadmap").insert({
                            "title": new_title.strip(),
                            "description": new_description.strip(),
                            "category": new_category.strip() or "General",
                            "status": new_status,
                            "release_notes": new_release_notes.strip(),
                            "sort_order": int(new_sort_order),
                            "is_published": bool(new_is_published),
                            "updated_at": datetime.now(timezone.utc).isoformat()
                        }).execute()
                        st.success("Roadmap feature save ho gaya.")
                        st.rerun()
                    except Exception as e:
                        st.error(f"Roadmap save nahi hua. Pehle migration 004 apply karein. Details: {e}")

            try:
                admin_roadmap_response = (
                    supabase.table("product_roadmap")
                    .select("*")
                    .order("sort_order")
                    .order("updated_at", desc=True)
                    .execute()
                )
                admin_roadmap_items = admin_roadmap_response.data or []

                if not admin_roadmap_items:
                    st.info("Abhi roadmap mein koi feature add nahi hua.")
                for roadmap_item in admin_roadmap_items:
                    item_id = roadmap_item["id"]
                    with st.container(border=True):
                        st.markdown(f"**{roadmap_item.get('title', 'Untitled')}**")
                        with st.form(f"roadmap_edit_form_{item_id}"):
                            edit_title = st.text_input("Feature name", value=roadmap_item.get("title") or "", key=f"roadmap_title_{item_id}")
                            edit_description = st.text_area("Description", value=roadmap_item.get("description") or "", key=f"roadmap_description_{item_id}")
                            edit_category = st.text_input("Category", value=roadmap_item.get("category") or "General", key=f"roadmap_category_{item_id}")
                            status_values = ["Live", "In Development", "Planned", "Future"]
                            current_status = roadmap_item.get("status") or "Planned"
                            if current_status not in status_values:
                                status_values.append(current_status)
                            edit_status = st.selectbox("Status", status_values, index=status_values.index(current_status), key=f"roadmap_status_{item_id}")
                            edit_notes = st.text_area("Update details", value=roadmap_item.get("release_notes") or "", key=f"roadmap_notes_{item_id}")
                            edit_order = st.number_input("Display order", min_value=0, max_value=10000, value=int(roadmap_item.get("sort_order") or 0), step=10, key=f"roadmap_order_{item_id}")
                            edit_published = st.checkbox("Published publicly", value=bool(roadmap_item.get("is_published")), key=f"roadmap_published_{item_id}")
                            save_roadmap_item = st.form_submit_button("💾 Save Feature")
                        if save_roadmap_item:
                            if not edit_title.strip() or not edit_description.strip():
                                st.warning("Feature name aur description khali nahi ho sakte.")
                            else:
                                try:
                                    supabase.table("product_roadmap").update({
                                        "title": edit_title.strip(),
                                        "description": edit_description.strip(),
                                        "category": edit_category.strip() or "General",
                                        "status": edit_status,
                                        "release_notes": edit_notes.strip(),
                                        "sort_order": int(edit_order),
                                        "is_published": bool(edit_published),
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    }).eq("id", item_id).execute()
                                    st.success("Roadmap feature update ho gaya.")
                                    st.rerun()
                                except Exception as e:
                                    st.error(f"Roadmap update error: {e}")
                        if st.button("🗑️ Delete Feature", key=f"roadmap_delete_{item_id}"):
                            try:
                                supabase.table("product_roadmap").delete().eq("id", item_id).execute()
                                st.success("Roadmap feature delete ho gaya.")
                                st.rerun()
                            except Exception as e:
                                st.error(f"Roadmap delete error: {e}")
            except Exception as e:
                st.info(f"Roadmap table abhi available nahi hai. Supabase mein migration 004 apply karein. Details: {e}")

        try:
            profiles_response = (
                supabase.table("customer_profiles")
                .select("user_id,full_name,email,phone,created_at")
                .order("created_at", desc=True)
                .execute()
            )
            profiles = profiles_response.data or []

            app_owners_response = (
                supabase.table("user_apps")
                .select("user_id")
                .execute()
            )
            app_counts = Counter(
                row["user_id"] for row in (app_owners_response.data or [])
            )

            total_customers = len(profiles)
            total_customer_apps = sum(app_counts.values())
            metric_a, metric_b = st.columns(2)
            metric_a.metric("Total Registrations", total_customers)
            metric_b.metric("Apps Created", total_customer_apps)

            if profiles:
                dashboard_rows = []
                for profile in profiles:
                    dashboard_rows.append({
                        "Name": profile.get("full_name") or "—",
                        "Email": profile.get("email") or "—",
                        "Mobile": profile.get("phone") or "Not provided",
                        "Registration Date": profile.get("created_at") or "—",
                        "Apps Created": app_counts.get(profile["user_id"], 0)
                    })
                st.dataframe(dashboard_rows, use_container_width=True, hide_index=True)
            else:
                st.info("Abhi koi customer registration record nahi mila.")

            st.caption("Customer passwords kabhi dashboard mein store ya display nahi kiye jaate.")

        except Exception as e:
            st.error(f"Admin Dashboard load error: {e}")

        st.divider()
        st.markdown("## 🛡️ APPORA Admin Inbox")

        st.write("Customers ke sujhav aur shikayatein yahan dekhein.")

        try:

            admin_messages = (
                supabase.table("support_messages")
                .select(
                    "id,user_id,category,message,"
                    "admin_reply,status,created_at"
                )
                .order("created_at", desc=True)
                .execute()
            )

            if admin_messages.data:

                st.success(
                    f"Total Messages: {len(admin_messages.data)}"
                )

                for msg in admin_messages.data:

                    with st.container(border=True):

                        st.markdown(
                            f"### Message #{msg['id']}"
                        )

                        st.write(
                            "**Customer ID:**",
                            msg["user_id"]
                        )

                        st.write(
                            "**Category:**",
                            msg["category"]
                        )

                        st.write("**Customer Message:**")
                        st.write(msg["message"])

                        st.write(
                            "**Current Status:**",
                            msg.get("status") or "Pending"
                        )

                        with st.form(
                            f"admin_reply_form_{msg['id']}"
                        ):

                            reply = st.text_area(
                                "Admin Reply",
                                value=msg.get("admin_reply") or "",
                                key=f"admin_reply_{msg['id']}"
                            )

                            status_options = [
                                "Pending",
                                "In Progress",
                                "Solved"
                            ]

                            current_status = (
                                msg.get("status") or "Pending"
                            )

                            if current_status not in status_options:
                                status_options.insert(
                                    0,
                                    current_status
                                )

                            selected_status = st.selectbox(
                                "Update Status",
                                status_options,
                                index=status_options.index(
                                    current_status
                                ),
                                key=f"admin_status_{msg['id']}"
                            )

                            save_reply = st.form_submit_button(
                                "💬 Save Reply"
                            )

                            if save_reply:

                                try:

                                    supabase.table(
                                        "support_messages"
                                    ).update({

                                        "admin_reply": reply.strip(),
                                        "status": selected_status,
                                        "replied_at": datetime.now(
                                            timezone.utc
                                        ).isoformat()

                                    }).eq(
                                        "id",
                                        msg["id"]
                                    ).execute()

                                    st.success(
                                        "Reply successfully save ho gaya!"
                                    )

                                    st.rerun()

                                except Exception as e:
                                    st.error(
                                        f"Reply save error: {e}"
                                    )

            else:
                st.info("Abhi koi customer message nahi aaya.")

        except Exception as e:
            st.error(f"Admin Inbox error: {e}")

# -------------------------------
# APPORA FOOTER
# -------------------------------

st.markdown("""
<div class="footer">
    APPORA AI © 2026<br>
    Build Your Ideas. Create Your Apps.
</div>
""", unsafe_allow_html=True)
