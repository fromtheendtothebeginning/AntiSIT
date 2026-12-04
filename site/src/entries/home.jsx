import { mount } from "../lib/mount.jsx";
import Layout from "../components/Layout.jsx";
import HomePage from "../pages/HomePage.jsx";
import "../styles/index.css";

mount(
  <Layout page="home">
    <HomePage />
  </Layout>
);
