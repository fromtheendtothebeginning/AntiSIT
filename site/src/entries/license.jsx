import { mount } from "../lib/mount.jsx";
import Layout from "../components/Layout.jsx";
import LicensePage from "../pages/LicensePage.jsx";
import "../styles/index.css";

mount(
  <Layout page="license">
    <LicensePage />
  </Layout>
);
