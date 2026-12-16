// WebStoreInjector.js
// Injects "Add to Albor" into Chrome Web Store, Edge Add-ons and Firefox Add-ons pages

(function () {
  "use strict";
  // Runs in Nook's isolated "NookWebStore" content world, never the page world.
  if (window.__nookWebStoreInjected) return;
  window.__nookWebStoreInjected = true;

  const CHROME_STORE_PATTERNS = [
    /^https?:\/\/chrome\.google\.com\/webstore\/.+?\/([a-z]{32})(?=[\/#?]|$)/,
    /^https?:\/\/chromewebstore\.google\.com\/detail\/.+?\/([a-z]{32})(?=[\/#?]|$)/,
  ];

  const EDGE_STORE_PATTERN =
    /^https?:\/\/microsoftedge\.microsoft\.com\/addons\/detail\/.+?\/([a-z]{32})(?=[\/#?]|$)/;

  // The slug; Nook resolves it through the AMO API.
  const FIREFOX_STORE_PATTERN =
    /^https:\/\/addons\.mozilla\.org\/[^\/]+\/firefox\/addon\/([^\/?#]+)/;

  function getExtensionId() {
    const url = window.location.href;

    // Try Chrome Web Store patterns
    for (const pattern of CHROME_STORE_PATTERNS) {
      const match = pattern.exec(url);
      if (match && match[1]) {
        return { id: match[1], store: "chrome" };
      }
    }

    // Try Edge Store pattern
    const edgeMatch = EDGE_STORE_PATTERN.exec(url);
    if (edgeMatch && edgeMatch[1]) {
      return { id: edgeMatch[1], store: "edge" };
    }

    const firefoxMatch = FIREFOX_STORE_PATTERN.exec(url);
    if (firefoxMatch && firefoxMatch[1]) {
      return { id: decodeURIComponent(firefoxMatch[1]), store: "firefox" };
    }

    return null;
  }

  let nextRequest = 0;

  function createNookButton(extensionId) {
    const button = document.createElement("button");
    button.className = "nook-install-button";
    button.textContent = "Checking Albor…";
    button.disabled = true;
    button.dataset.extensionId = extensionId;
    button.style.cssText = `
            background-color: #0A57D0;
            color: white;
            border: none;
            padding: 12px 24px;
            font-size: 14px;
            font-weight: 600;
            border-radius: 9999px;
            cursor: pointer;
            box-shadow: 0 1px 3px rgba(0, 0, 0, 0.12), 0 1px 2px rgba(0, 0, 0, 0.08);
            transition: all 0.2s ease;
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            min-width: 140px;
        `;

    button.addEventListener("mouseenter", () => {
      button.style.transform = "translateY(-1px)";
      button.style.boxShadow =
        "0 4px 8px rgba(0, 0, 0, 0.15), 0 2px 4px rgba(0, 0, 0, 0.1)";
    });

    button.addEventListener("mouseleave", () => {
      button.style.transform = "translateY(0)";
      button.style.boxShadow =
        "0 1px 3px rgba(0, 0, 0, 0.12), 0 1px 2px rgba(0, 0, 0, 0.08)";
    });

    button.addEventListener("click", (event) => {
      // Ignore clicks synthesized by page scripts; Nook also confirms natively.
      if (!event.isTrusted) return;
      const installed = button.dataset.installed === "true";
      button.disabled = true;
      button.dataset.busy = "true";
      button.textContent = installed ? "Removing…" : "Installing…";
      send(button, installed ? "removeExtension" : "installExtension");
    });

    send(button, "status");
    return button;
  }

  function replaceInstallButton() {
    const extensionInfo = getExtensionId();
    if (!extensionInfo) {
      return;
    }

    // Firefox Add-ons renders late: wait for its "Download Firefox" button rather than fall back.
    if (extensionInfo.store === "firefox") {
      const cta = document.querySelector(".GetFirefoxButton-button");
      if (cta && cta.parentElement) {
        cta.parentElement.insertBefore(
          createNookButton(extensionInfo.id),
          cta
        );
        cta.style.display = "none";
      }
      return;
    }

    // Selectors for store buttons
    const selectors = [
      'div[role="button"]', // New Chrome Web Store
      "button", // Generic buttons
      ".webstore-test-button-label", // Old Chrome Web Store
      '[aria-label*="Add to Chrome"]', // Aria label
      '[aria-label*="Remove from Chrome"]', // Already installed
    ];

    // Try to find and replace the install button
    for (const selector of selectors) {
      const buttons = document.querySelectorAll(selector);
      for (const button of buttons) {
        const text = button.textContent?.trim().toLowerCase() || "";
        const ariaLabel =
          button.getAttribute("aria-label")?.toLowerCase() || "";

        if (
          text.includes("add to chrome") ||
          text.includes("remove from chrome") ||
          ariaLabel.includes("add to chrome") ||
          ariaLabel.includes("remove from chrome") ||
          text === "unavailable" ||
          button.hasAttribute("disabled")
        ) {
          // Found the Chrome button - replace it
          const nookButton = createNookButton(extensionInfo.id);

          // Try to maintain the same parent structure
          if (button.parentElement) {
            button.parentElement.insertBefore(nookButton, button);
            button.style.display = "none";
            return;
          }
        }
      }
    }

    // If no button found, try to inject into common locations
    const headerSelectors = [
      ".e-f-oh", // Chrome Web Store header
      ".h-C-b-p", // Alternative header
      '[role="main"] > div:first-child', // Main content first child
    ];

    for (const selector of headerSelectors) {
      const container = document.querySelector(selector);
      if (container) {
        const nookButton = createNookButton(extensionInfo.id);
        const wrapper = document.createElement("div");
        wrapper.style.cssText = "display: inline-block; margin: 12px;";
        wrapper.appendChild(nookButton);
        container.appendChild(wrapper);
        return;
      }
    }
  }

  function send(button, action) {
    button.dataset.request = String(++nextRequest);
    window.webkit.messageHandlers.nookWebStore.postMessage({
      action, extensionId: button.dataset.extensionId, request: button.dataset.request,
    });
  }

  window.addEventListener("nookStoreState", (event) => {
    const button = document.querySelector(".nook-install-button");
    const state = event.detail;
    if (!button || state?.extensionId !== button.dataset.extensionId ||
        state.extensionId !== getExtensionId()?.id || state.request !== button.dataset.request) return;
    if (state.installed !== null) button.dataset.installed = String(state.installed);
    delete button.dataset.busy;
    button.disabled = false;
    button.textContent = button.dataset.installed === "true" ? "Remove from Albor" : "Add to Albor";
  });

  function reconcile() {
    const button = document.querySelector(".nook-install-button");
    const info = getExtensionId();
    if (button && button.dataset.extensionId !== info?.id) button.remove();
    if (info && !document.querySelector(".nook-install-button")) replaceInstallButton();
  }

  function refresh() {
    reconcile();
    const button = document.querySelector(".nook-install-button");
    if (button && !button.dataset.busy) send(button, "status");
  }

  reconcile();
  new MutationObserver(reconcile).observe(document.body, { childList: true, subtree: true });
  window.addEventListener("focus", refresh);
  window.addEventListener("pageshow", refresh);
  window.addEventListener("popstate", refresh);
})();
