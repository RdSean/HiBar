const container = document.getElementById("pet-container");

const CLICK_WINDOW_MS = 400;
const REACT_LEFT_SVG = "clawd-react-left.svg";
const REACT_RIGHT_SVG = "clawd-react-right.svg";
const REACT_DOUBLE_SVG = "clawd-react-double.svg";
const REACT_DRAG_SVG = "clawd-react-drag.svg";
const REACT_SINGLE_DURATION = 2500;
const REACT_DOUBLE_DURATION = 3500;
const SVG_IDLE_FOLLOW = "clawd-idle-follow.svg";

let isDragging = false;
let didDrag = false;
let lastScreenX = 0;
let lastScreenY = 0;
let mouseDownX = 0;
let mouseDownY = 0;
let pendingDx = 0;
let pendingDy = 0;
let dragRAF = null;
let clawdEl = null;
let pendingSwapToken = 0;
let currentState = "idle";
let currentDisplayedSvg = null;
let currentIdleSvg = SVG_IDLE_FOLLOW;
let clickCount = 0;
let clickTimer = null;
let firstClickDir = null;
let isReacting = false;
let isDragReacting = false;
let reactTimer = null;
let eyeTarget = null;
let bodyTarget = null;
let shadowTarget = null;
let lastEyeDx = 0;
let lastEyeDy = 0;
let eyeAttachToken = 0;
let svgRegistry = Object.create(null);

const DRAG_THRESHOLD = 3;

function postMessage(type, payload = {}) {
  const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.desktopPet;
  if (!handler) {
    return;
  }

  handler.postMessage({ type, ...payload });
}

function shouldTrackEyes(state, svg) {
  return (state === "idle" && svg === SVG_IDLE_FOLLOW) || state === "mini-idle";
}

function postDebug(message) {
  postMessage("debugLog", { message });
}

function setSvgTransform(target, cssTransform, svgTransform) {
  if (!target) {
    return;
  }

  target.style.transform = cssTransform;

  if (svgTransform && svgTransform !== "none") {
    target.setAttribute("transform", svgTransform);
  } else {
    target.removeAttribute("transform");
  }
}

async function loadSvgElement(svgFile) {
  const markup = svgRegistry[svgFile];
  if (!markup) {
    throw new Error(`Missing injected SVG: ${svgFile}`);
  }

  const doc = new DOMParser().parseFromString(markup, "image/svg+xml");
  const parserError = doc.querySelector("parsererror");
  if (parserError) {
    throw new Error("SVG parse error");
  }

  const svgRoot = document.importNode(doc.documentElement, true);
  svgRoot.id = "clawd";
  svgRoot.style.opacity = "0";
  return svgRoot;
}

function removeMountedSvg(exceptEl = null) {
  for (const child of [...container.querySelectorAll("#clawd")]) {
    if (child !== exceptEl) {
      child.remove();
    }
  }
}

async function swapToSvg(svgFile, stateForTracking = null) {
  const token = ++pendingSwapToken;

  try {
    const next = await loadSvgElement(svgFile);
    if (token !== pendingSwapToken) {
      return;
    }

    next.style.transition = "none";
    container.appendChild(next);
    removeMountedSvg(next);
    next.style.opacity = "1";
    clawdEl = next;
    currentDisplayedSvg = svgFile;

    if (stateForTracking && shouldTrackEyes(stateForTracking, svgFile)) {
      attachEyeTracking(next);
    }
  } catch (error) {
    if (token !== pendingSwapToken) {
      return;
    }

    const message = error instanceof Error ? error.message : String(error);
    postDebug(`Failed to load ${svgFile}: ${message}`);
  }
}

function applyEyeMove(dx, dy) {
  if (eyeTarget) {
    setSvgTransform(
      eyeTarget,
      `translate(${dx}px, ${dy}px)`,
      `translate(${dx} ${dy})`
    );
  }

  if (bodyTarget || shadowTarget) {
    const bdx = Math.round(dx * 0.33 * 2) / 2;
    const bdy = Math.round(dy * 0.33 * 2) / 2;
    if (bodyTarget) {
      setSvgTransform(
        bodyTarget,
        `translate(${bdx}px, ${bdy}px)`,
        `translate(${bdx} ${bdy})`
      );
    }
    if (shadowTarget) {
      const absDx = Math.abs(bdx);
      const scaleX = 1 + absDx * 0.15;
      const shiftX = Math.round(bdx * 0.3 * 2) / 2;
      setSvgTransform(
        shadowTarget,
        `translate(${shiftX}px, 0) scaleX(${scaleX})`,
        `translate(${shiftX} 0) scale(${scaleX} 1)`
      );
    }
  }
}

function attachEyeTracking(svgRoot) {
  const token = ++eyeAttachToken;
  eyeTarget = null;
  bodyTarget = null;
  shadowTarget = null;

  if (token !== eyeAttachToken || !svgRoot || !svgRoot.isConnected) {
    return;
  }

  const eyes = svgRoot.querySelector("#eyes-js");
  if (!eyes) {
    postDebug(`Missing eye targets in ${currentDisplayedSvg ?? "unknown"}`);
    return;
  }

  eyeTarget = eyes;
  bodyTarget = svgRoot.querySelector("#body-js");
  shadowTarget = svgRoot.querySelector("#shadow-js");
  postDebug(`Eye tracking attached for ${currentDisplayedSvg ?? "unknown"}`);
  applyEyeMove(lastEyeDx, lastEyeDy);
}

function detachEyeTracking() {
  eyeAttachToken += 1;
  setSvgTransform(eyeTarget, "none", "none");
  setSvgTransform(bodyTarget, "none", "none");
  setSvgTransform(shadowTarget, "none", "none");
  eyeTarget = null;
  bodyTarget = null;
  shadowTarget = null;
}

function endReaction() {
  if (!isReacting) {
    return;
  }

  isReacting = false;
  reactTimer = null;
  postMessage("resumeCursorPolling");
}

function playReaction(svgFile, durationMs) {
  isReacting = true;
  detachEyeTracking();
  postMessage("pauseCursorPolling");
  swapToSvg(svgFile);
  reactTimer = setTimeout(endReaction, durationMs);
}

function cancelReaction() {
  if (clickTimer) {
    clearTimeout(clickTimer);
    clickTimer = null;
    clickCount = 0;
    firstClickDir = null;
  }
  if (isReacting) {
    if (reactTimer) {
      clearTimeout(reactTimer);
      reactTimer = null;
    }
    isReacting = false;
  }
  if (isDragReacting) {
    isDragReacting = false;
  }
}

function startDragReaction() {
  if (isDragReacting) {
    return;
  }

  if (isReacting) {
    if (reactTimer) {
      clearTimeout(reactTimer);
      reactTimer = null;
    }
    isReacting = false;
  }

  isDragReacting = true;
  detachEyeTracking();
  postMessage("pauseCursorPolling");
  swapToSvg(REACT_DRAG_SVG);
}

function endDragReaction() {
  if (!isDragReacting) {
    return;
  }

  isDragReacting = false;
  applyCurrentState();
  postMessage("resumeCursorPolling");
}

function applyCurrentState() {
  if (clawdEl && clawdEl.isConnected && currentDisplayedSvg === currentIdleSvg) {
    if (shouldTrackEyes(currentState, currentIdleSvg) && !eyeTarget) {
      attachEyeTracking(clawdEl);
    } else if (!shouldTrackEyes(currentState, currentIdleSvg)) {
      detachEyeTracking();
    }
    return;
  }

  detachEyeTracking();
  swapToSvg(currentIdleSvg, currentState);
}

function handleClick(clientX) {
  if (isReacting || isDragReacting) {
    return;
  }

  if (currentIdleSvg !== "clawd-idle-follow.svg" && currentIdleSvg !== "clawd-idle-living.svg") {
    postMessage("focusSession");
    return;
  }

  clickCount += 1;
  if (clickCount === 1) {
    firstClickDir = clientX < container.offsetWidth / 2 ? "left" : "right";
    postMessage("focusSession");
  }

  if (clickTimer) {
    clearTimeout(clickTimer);
    clickTimer = null;
  }

  if (clickCount >= 4) {
    clickCount = 0;
    firstClickDir = null;
    playReaction(REACT_DOUBLE_SVG, REACT_DOUBLE_DURATION);
  } else if (clickCount >= 2) {
    clickTimer = setTimeout(() => {
      clickTimer = null;
      const svg = firstClickDir === "left" ? REACT_LEFT_SVG : REACT_RIGHT_SVG;
      clickCount = 0;
      firstClickDir = null;
      playReaction(svg, REACT_SINGLE_DURATION);
    }, CLICK_WINDOW_MS);
  } else {
    clickTimer = setTimeout(() => {
      clickTimer = null;
      clickCount = 0;
      firstClickDir = null;
    }, CLICK_WINDOW_MS);
  }
}

container.addEventListener("pointerdown", (event) => {
  if (event.button !== 0) {
    return;
  }

  container.setPointerCapture(event.pointerId);
  isDragging = true;
  didDrag = false;
  lastScreenX = event.screenX;
  lastScreenY = event.screenY;
  mouseDownX = event.clientX;
  mouseDownY = event.clientY;
  pendingDx = 0;
  pendingDy = 0;
  container.classList.add("dragging");
});

document.addEventListener("pointermove", (event) => {
  if (!isDragging) {
    return;
  }

  pendingDx += event.screenX - lastScreenX;
  pendingDy += event.screenY - lastScreenY;
  lastScreenX = event.screenX;
  lastScreenY = event.screenY;

  if (!didDrag) {
    const totalDx = event.clientX - mouseDownX;
    const totalDy = event.clientY - mouseDownY;
    if (Math.abs(totalDx) > DRAG_THRESHOLD || Math.abs(totalDy) > DRAG_THRESHOLD) {
      didDrag = true;
      startDragReaction();
    }
  }

  if (!dragRAF) {
    dragRAF = setTimeout(() => {
      postMessage("moveWindowBy", { dx: pendingDx, dy: pendingDy });
      pendingDx = 0;
      pendingDy = 0;
      dragRAF = null;
    }, 0);
  }
});

function stopDrag() {
  if (!isDragging) {
    return;
  }

  isDragging = false;
  container.classList.remove("dragging");

  if (pendingDx !== 0 || pendingDy !== 0) {
    if (dragRAF) {
      clearTimeout(dragRAF);
      dragRAF = null;
    }
    postMessage("moveWindowBy", { dx: pendingDx, dy: pendingDy });
    pendingDx = 0;
    pendingDy = 0;
  }

  if (didDrag) {
    postMessage("dragEnd");
  }
  endDragReaction();
}

document.addEventListener("pointerup", (event) => {
  if (event.button !== 0) {
    return;
  }

  const wasDrag = didDrag;
  stopDrag();
  if (!wasDrag) {
    handleClick(event.clientX);
  }
});

container.addEventListener("pointercancel", stopDrag);
container.addEventListener("lostpointercapture", () => {
  if (isDragging) {
    stopDrag();
  }
});
window.addEventListener("blur", stopDrag);

window.desktopPetSetState = (state, svg) => {
  currentState = state;
  currentIdleSvg = svg;

  if (isDragging || isDragReacting) {
    return;
  }

  cancelReaction();
  applyCurrentState();
};

window.desktopPetSetEye = (dx, dy) => {
  lastEyeDx = dx;
  lastEyeDy = dy;

  if (!eyeTarget && shouldTrackEyes(currentState, currentDisplayedSvg) && clawdEl?.isConnected) {
    attachEyeTracking(clawdEl);
  }

  applyEyeMove(dx, dy);
};

document.addEventListener("contextmenu", (event) => {
  event.preventDefault();
  postMessage("showContextMenu");
});

window.desktopPetBeginSVGRegistry = () => {
  svgRegistry = Object.create(null);
};

window.desktopPetAppendSVG = (name, markup) => {
  if (!name || typeof markup !== "string") {
    return;
  }

  svgRegistry[name] = markup;
};

window.desktopPetCommitSVGRegistry = () => {
  postDebug(`Injected ${Object.keys(svgRegistry).length} SVG assets`);
};

window.desktopPetSetSVGRegistry = (registry) => {
  svgRegistry = registry || Object.create(null);
  window.desktopPetCommitSVGRegistry();
};
