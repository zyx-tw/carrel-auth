import { createRoot } from "react-dom/client";
import { StrictMode } from "react";
import { KcPage } from "./kc.gen";
import { getKcContextMock } from "./login/mock";

// `npm run dev` has no Keycloak behind it. `?page=error.ftl` draws another
// page, `?message=` puts a message on it.
if (import.meta.env.DEV) {
    const q = new URLSearchParams(location.search);
    const pageId = (q.get("page") ?? "login.ftl") as "login.ftl";
    const provider = (id: string, name: string) => ({ loginUrl: "#", alias: id, providerId: id, displayName: name, iconClasses: "" });
    const said = q.get("message");
    window.kcContext = getKcContextMock({
        pageId,
        overrides: {
            realm: { displayName: "Carrel" },
            social: { providers: [provider("google", "Google"), provider("github", "GitHub")] },
            ...(said ? { message: { type: "error", summary: said } } : {})
        }
    });
}

createRoot(document.getElementById("root")!).render(
    <StrictMode>{!window.kcContext ? <h1>No Keycloak context</h1> : <KcPage kcContext={window.kcContext} />}</StrictMode>
);
