import { Suspense, lazy } from "react";
import type { KcContext } from "./KcContext";
import { useI18n } from "./i18n";
import DefaultPage from "keycloakify/login/DefaultPage";
import Template from "./Template";
import Login from "./pages/Login";

const UserProfileFormFields = lazy(
    () => import("keycloakify/login/UserProfileFormFields")
);

// Sign-in is drawn here. Every other page keeps Keycloak's markup inside the
// same frame and style sheet, with none of Keycloak's own styles.
export default function KcPage(props: { kcContext: KcContext }) {
    const { kcContext } = props;
    const { i18n } = useI18n({ kcContext });
    const page = { i18n, classes: {}, Template, doUseDefaultCss: false };
    return (
        <Suspense>
            {kcContext.pageId === "login.ftl" ? (
                <Login kcContext={kcContext} {...page} />
            ) : (
                <DefaultPage
                    kcContext={kcContext}
                    {...page}
                    UserProfileFormFields={UserProfileFormFields}
                    doMakeUserConfirmPassword={true}
                />
            )}
        </Suspense>
    );
}
