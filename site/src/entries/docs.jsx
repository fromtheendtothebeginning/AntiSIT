import { mount } from "../lib/mount.jsx";
import Layout from "../components/Layout.jsx";
import DocsPage from "../pages/DocsPage.jsx";
import { docIdFromPath } from "../lib/site.js";
import "../styles/index.css";

mount(
  <Layout page="docs">
    <DocsPage sub={docIdFromPath(window.location.pathname)} />
  </Layout>
);
