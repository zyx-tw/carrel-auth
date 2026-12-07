/* eslint-disable @typescript-eslint/no-unused-vars */
import { i18nBuilder } from "keycloakify/login";
import type { ThemeName } from "../kc.gen";

// The words this site changes. Keycloak's own English stays for the rest.
const { useI18n, ofTypeI18n } = i18nBuilder
    .withThemeName<ThemeName>()
    .withCustomTranslations({
        en: {
            errorTitle: "Cannot sign in",
            backToApplication: "Back",
            federatedIdentityExistsMessage:
                "An account with this name or email already exists. Sign in the way you did the first time."
        }
    })
    .build();

type I18n = typeof ofTypeI18n;

export { useI18n, type I18n };
